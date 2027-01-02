use crate::{Document, Result, Tag};
use std::collections::{HashMap, HashSet};

#[derive(Clone, Copy, Debug, Default)]
pub struct Layout {
    pub columns: Option<usize>,
    pub frame_width: Option<usize>,
    pub frame_height: Option<usize>,
    pub margin: isize,
    pub spacing: isize,
}
#[derive(Debug)]
pub struct Clip {
    pub name: String,
    pub frames: Vec<i32>,
    pub fps: f32,
    pub holds: Vec<f64>,
    pub looping: bool,
}
#[derive(Debug)]
pub struct Sheet {
    pub image: String,
    pub width: usize,
    pub height: usize,
    pub frame_width: usize,
    pub frame_height: usize,
    pub columns: usize,
    pub margin: isize,
    pub spacing: isize,
    pub palette: Vec<u32>,
    pub indices: Vec<u8>,
    pub clips: Vec<Clip>,
}

impl Tag<'_> {
    fn sequence(&self) -> Vec<i32> {
        let mut sequence: Vec<_> = (self.from as i32..=self.to as i32).collect();
        if self.direction & 1 != 0 {
            sequence.reverse()
        }
        let turns = self.direction >= 2;
        let count = sequence.len();
        if self.repeats == 0 {
            if turns && count > 2 {
                for i in (1..count - 1).rev() {
                    sequence.push(sequence[i])
                }
            }
        } else {
            let skip = usize::from(turns && count > 1);
            for pass in 1..self.repeats {
                if sequence.len() + count - skip > 256 {
                    break;
                }
                for i in skip..count {
                    let source = if turns && pass % 2 == 1 {
                        count - 1 - i
                    } else {
                        i
                    };
                    sequence.push(sequence[source]);
                }
            }
        }
        sequence
    }
}
struct ColorTable<'a> {
    cache: &'a mut [(u32, u8); 512],
    colors: &'a mut HashMap<u32, u8>,
}

impl ColorTable<'_> {
    #[inline(always)]
    fn id(&mut self, color: u32) -> u8 {
        let h = (color.wrapping_mul(0x9e3779b1) >> 23) as usize;
        let slot = self.cache[h];
        if slot.0 == color {
            return slot.1;
        }
        let alt = self.cache[h ^ 1];
        if alt.0 == color {
            return alt.1;
        }
        self.insert(color, h)
    }

    #[inline(never)]
    fn insert(&mut self, color: u32, h: usize) -> u8 {
        let next = u8::try_from(self.colors.len() + 1).unwrap_or(u8::MAX);
        let id = *self.colors.entry(color).or_insert(next);
        let prev = self.cache[h];
        if prev.0 != 0 {
            self.cache[h ^ 1] = prev;
        }
        self.cache[h] = (color, id);
        id
    }
}

fn clipped_span(origin: i128, limit: usize, bound: usize) -> (usize, usize) {
    let limit_i = limit as i128;
    let bound_i = bound as i128;
    if limit == 0 || bound == 0 || origin >= bound_i || origin + limit_i <= 0 {
        return (0, 0);
    }
    let lo = if origin < 0 { (-origin) as usize } else { 0 };
    let hi = if bound_i - origin < limit_i {
        (bound_i - origin) as usize
    } else {
        limit
    };
    if lo < hi { (lo, hi) } else { (0, 0) }
}

fn register_colors(src: &[u32], table: &mut ColorTable<'_>) {
    for &color in src {
        if color & 255 != 0 {
            table.id(color);
        }
    }
}

fn register_outside(src: &[u32], table: &mut ColorTable<'_>, outside: &mut bool) {
    for &color in src {
        if color & 255 != 0 && table.id(color) <= 60 {
            *outside = true;
        }
    }
}

#[inline(always)]
fn write_span(dst: &mut [u8], src: &[u32], table: &mut ColorTable<'_>) {
    for (index, &color) in dst.iter_mut().zip(src) {
        if color & 255 == 0 {
            continue;
        }
        let id = table.id(color);
        if id <= 60 {
            *index = id;
        }
    }
}

impl Document<'_> {
    fn clip(
        &self,
        name: String,
        frames: Vec<i32>,
        start: usize,
        end: usize,
        looping: bool,
    ) -> Clip {
        let sum: usize = self.frames[start..=end]
            .iter()
            .map(|f| f.duration as usize)
            .sum();
        let average = sum / (end - start + 1);
        let fps = if average > 0 {
            (1000.0 / average as f32).min(240.0)
        } else {
            10.0
        };
        let time = |i: i32| self.frames[i as usize].duration.max(1);
        let holds = if frames.iter().any(|&i| time(i) != time(frames[0])) {
            frames.iter().map(|&i| time(i) as f64 / 1000.0).collect()
        } else {
            Vec::new()
        };
        Clip {
            name,
            frames,
            fps,
            holds,
            looping,
        }
    }
    fn clips(&self) -> Result<Vec<Clip>> {
        if self.tags.is_empty() {
            let n = self.frames.len().min(256);
            let mut clip = self.clip("default".into(), (0..n as i32).collect(), 0, n - 1, true);
            if n == 1 {
                clip.fps = 0.0
            }
            return Ok(vec![clip]);
        }
        let mut clips = Vec::with_capacity(self.tags.len().min(64));
        let mut used = HashSet::new();
        for (index, tag) in self.tags.iter().enumerate() {
            let frames = tag.sequence();
            if frames.len() > 256 {
                return Err(format!(
                    "aseprite tag {} needs {} frames, limit 256",
                    tag.name,
                    frames.len()
                ));
            }
            if index >= 64 {
                continue;
            }
            let mut name = if tag.name.is_empty() {
                format!("clip{index}")
            } else {
                tag.name.to_owned()
            };
            if used.contains(&name) {
                let mut n = 2;
                while used.contains(&format!("{name}{n}")) {
                    n += 1
                }
                name.push_str(&n.to_string());
            }
            used.insert(name.clone());
            clips.push(self.clip(name, frames, tag.from, tag.to, tag.repeats == 0));
        }
        Ok(clips)
    }

    pub fn make_sprite_sheet(&self, image: &str, layout: Layout) -> Result<Sheet> {
        let fw = layout.frame_width.unwrap_or(self.width);
        let fh = layout.frame_height.unwrap_or(self.height);
        if !(1..=512).contains(&fw) || !(1..=512).contains(&fh) {
            return Err(format!(
                "aseprite frame [{fw}, {fh}] is too large for pixel art (limit 512)"
            ));
        }
        let columns = layout
            .columns
            .unwrap_or_else(|| (self.frames.len() as f64).sqrt().round() as usize);
        if columns == 0 {
            return Err("aseprite atlas needs at least one column".into());
        }
        let rows = self.frames.len().div_ceil(columns);
        let Layout {
            margin, spacing, ..
        } = layout;
        let dimension = |n: usize, size: usize| {
            let n = isize::try_from(n).ok()?;
            margin
                .checked_mul(2)?
                .checked_add(n.checked_mul(size as isize)?)?
                .checked_add((n - 1).checked_mul(spacing)?)
        };
        let width = dimension(columns, fw).ok_or("aseprite atlas size overflows")?;
        let height = dimension(rows, fh).ok_or("aseprite atlas size overflows")?;
        if width > 512 || height > 512 {
            return Err(format!(
                "aseprite atlas is {width} by {height}, pixel art is limited to 512"
            ));
        }
        let refused = || format!("aseprite atlas of {width} by {height} is refused");
        let width = usize::try_from(width).map_err(|_| refused())?;
        let height = usize::try_from(height).map_err(|_| refused())?;
        let mut outside = false;
        let mut indices = vec![0; width * height];
        let mut cache = [(0u32, 0u8); 512];
        let mut colors = HashMap::new();
        let mut table = ColorTable {
            cache: &mut cache,
            colors: &mut colors,
        };
        let draw_w = self.width.min(fw);
        let draw_h = self.height.min(fh);
        self.compose_frames(|frame, canvas| {
            let col = frame % columns;
            let row = frame / columns;
            let step = |n: usize, size: usize| {
                (n as i128) * (size as i128 + spacing as i128) + margin as i128
            };
            let (ox, oy) = (step(col, fw), step(row, fh));
            let (xlo, xhi) = clipped_span(ox, draw_w, width);
            let (ylo, yhi) = clipped_span(oy, draw_h, height);
            let dst_x = if xlo < xhi {
                (ox + xlo as i128) as usize
            } else {
                0
            };
            let mut rows = canvas.chunks_exact(self.width);
            for _ in 0..ylo {
                if let Some(src) = rows.next() {
                    register_outside(&src[..draw_w], &mut table, &mut outside);
                    register_colors(&src[draw_w..], &mut table);
                }
            }
            for y in ylo..yhi {
                let Some(src) = rows.next() else { break };
                let py = (oy + y as i128) as usize;
                if xlo > 0 {
                    register_outside(&src[..xlo], &mut table, &mut outside);
                }
                if xlo < xhi {
                    let dst = &mut indices[py * width + dst_x..py * width + dst_x + (xhi - xlo)];
                    write_span(dst, &src[xlo..xhi], &mut table);
                }
                if xhi < draw_w {
                    register_outside(&src[xhi..draw_w], &mut table, &mut outside);
                }
                if draw_w < self.width {
                    register_colors(&src[draw_w..], &mut table);
                }
            }
            for _ in yhi..draw_h {
                if let Some(src) = rows.next() {
                    register_outside(&src[..draw_w], &mut table, &mut outside);
                    register_colors(&src[draw_w..], &mut table);
                }
            }
            for src in rows {
                register_colors(src, &mut table);
            }
        })?;
        if outside {
            return Err(format!("aseprite atlas of {width} by {height} is refused"));
        }
        if colors.len() > 60 {
            return Err(format!(
                "aseprite sprite has {} colours, limit 60 — flatten the art or reduce the palette",
                colors.len()
            ));
        }
        let mut palette = Vec::with_capacity(colors.len() + 1);
        palette.push(0);
        palette.extend(colors.keys());
        palette.sort_unstable();
        let mut remap = [0u8; 61];
        for (i, color) in palette.iter().enumerate().skip(1) {
            remap[usize::from(colors[color])] = i as u8
        }
        for v in &mut indices {
            *v = remap[*v as usize]
        }
        Ok(Sheet {
            image: image.into(),
            width,
            height,
            frame_width: fw,
            frame_height: fh,
            columns,
            margin,
            spacing,
            palette,
            indices,
            clips: self.clips()?,
        })
    }
}
