use super::*;

const LONGEST: usize = 64;
const SHORTEST_CUT: f32 = 16.;
const KEY_STEPS: f32 = 256.;

/// A path whose straight middle is taken out. Its shadow is the shadow of the
/// whole path with the columns and rows after `at` repeated `cut` times.
pub(super) struct Slices {
    pub matrix: Transform,
    at: [f32; 2],
    cut: [f32; 2],
}

fn command_point_count(op: u32) -> usize {
    match op {
        0 | 1 => 1,
        2 => 2,
        3 => 3,
        _ => 0,
    }
}

impl Slices {
    pub fn shrink(&self, area: Rect) -> Rect {
        let [width, height] = self.cut;
        rect(
            area.left().0,
            area.top().0,
            area.size.width.0 - width,
            area.size.height.0 - height,
        )
    }

    /// Where the repeated middle of `area` starts and how long it is, in
    /// parts of the shrunk area.
    pub fn repeated(&self, area: Rect) -> [f32; 4] {
        let size = self.shrink(area).size;
        [
            (self.at[0] - area.left().0) / size.width.0,
            (self.at[1] - area.top().0) / size.height.0,
            self.cut[0] / size.width.0,
            self.cut[1] / size.height.0,
        ]
    }

    pub fn append_key(&self, item: &Record, out: &mut Vec<u8>) {
        let Some(commands) = item.path else { return };
        out.reserve(item.p[16..].len() + commands.len());
        out.extend_from_slice(&item.p[16..]);
        for command in commands.as_chunks::<28>().0 {
            let count = command_point_count(word(command, 0));
            out.extend_from_slice(&command[..4]);
            for n in 0..count {
                let point = floats::<2>(command, 4 + 8 * n);
                for (axis, origin) in [self.matrix.tx, self.matrix.ty].into_iter().enumerate() {
                    let mut value = point[axis];
                    if value * self.matrix.sx + origin > self.at[axis] {
                        value -= self.cut[axis] / self.matrix.sx;
                    }
                    let pixels = value * self.matrix.sx + origin;
                    out.extend_from_slice(&((pixels * KEY_STEPS).round() as i32).to_le_bytes());
                }
            }
        }
    }

    pub fn build_path(&self, item: &Record) -> Vec<u8> {
        let Some(commands) = item.path else {
            return Vec::new();
        };
        let mut path = commands.to_vec();
        for command in path.as_chunks_mut::<28>().0 {
            let count = command_point_count(word(command, 0));
            for n in 0..count {
                let mut point = floats::<2>(command, 4 + 8 * n);
                for (axis, origin) in [self.matrix.tx, self.matrix.ty].into_iter().enumerate() {
                    if point[axis] * self.matrix.sx + origin > self.at[axis] {
                        point[axis] -= self.cut[axis] / self.matrix.sx;
                    }
                    let place = 4 + 8 * n + 4 * axis;
                    command[place..place + 4].copy_from_slice(&point[axis].to_le_bytes());
                }
            }
        }
        path
    }
}

#[derive(Clone, Copy)]
struct Edge {
    points: [[f32; 2]; 4],
    count: usize,
}

const MAX_EDGES: usize = LONGEST + 1;
const MAX_STOPS: usize = MAX_EDGES * 4;

fn edges(commands: &[u8], m: Transform, out: &mut [Edge; MAX_EDGES]) -> Option<usize> {
    let mut len = 0usize;
    let (mut from, mut start) = ([0f32; 2], [0f32; 2]);
    let line = |a, b| Edge {
        points: [a, b, a, b],
        count: 2,
    };
    for command in commands.as_chunks::<28>().0 {
        let point = |n: usize| {
            let [x, y] = floats(command, 4 + 8 * n);
            [x * m.sx + m.tx, y * m.sy + m.ty]
        };
        match word(command, 0) {
            0 => {
                if len != 0 {
                    out[len] = line(from, start);
                    len += 1;
                }
                (from, start) = (point(0), point(0));
            }
            1 => {
                out[len] = line(from, point(0));
                len += 1;
                from = point(0);
            }
            2 => {
                out[len] = Edge {
                    points: [from, point(0), point(1), from],
                    count: 3,
                };
                len += 1;
                from = point(1);
            }
            3 => {
                out[len] = Edge {
                    points: [from, point(0), point(1), point(2)],
                    count: 4,
                };
                len += 1;
                from = point(2);
            }
            4 => {
                out[len] = line(from, start);
                len += 1;
                from = start;
            }
            _ => return None,
        }
    }
    out[len] = line(from, start);
    len += 1;
    Some(len)
}

fn widest_gap(edges: &[Edge], axis: usize) -> Option<(f32, f32)> {
    let mut stops = [0f32; MAX_STOPS];
    let mut stops_len = 0usize;
    let mut spans = [(0f32, 0f32); MAX_EDGES];
    let mut spans_len = 0usize;
    for edge in edges {
        let points = &edge.points[..edge.count];
        let first_other = points[0][1 - axis];
        let mut flat = true;
        let mut min_a = f32::INFINITY;
        let mut max_a = f32::NEG_INFINITY;
        let mut has_nan = false;
        for p in points {
            let v = p[axis];
            stops[stops_len] = v;
            stops_len += 1;
            if p[1 - axis] != first_other {
                flat = false;
            }
            if v.is_nan() {
                has_nan = true;
            } else {
                if v < min_a {
                    min_a = v;
                }
                if v > max_a {
                    max_a = v;
                }
            }
        }
        if !flat {
            if has_nan {
                return None;
            }
            spans[spans_len] = (min_a, max_a);
            spans_len += 1;
        }
    }
    let stops = &mut stops[..stops_len];
    stops.sort_by(f32::total_cmp);
    let spans = &spans[..spans_len];
    stops
        .windows(2)
        .map(|pair| (pair[0], pair[1]))
        .filter(|&(low, high)| {
            !(high - low < SHORTEST_CUT)
                && spans
                    .iter()
                    .all(|&(min_a, max_a)| max_a <= low || min_a >= high)
        })
        .max_by(|a, b| (a.1 - a.0).total_cmp(&(b.1 - b.0)))
}

/// Takes whole pixels out of a filled path drawn with the scale of `m`, so far
/// from its corners that a blur reaching `reach` pixels can't tell.
pub(super) fn slices(item: &Record, m: Transform, reach: f32) -> Option<Slices> {
    let commands = item.path?;
    if item.op != 6
        || word(item.p, 16) == 1
        || commands.len() > LONGEST * 28
        || m.kx != 0.
        || m.ky != 0.
        || m.sx <= 0.
        || m.sx != m.sy
    {
        return None;
    }
    let mut edge_buf = [Edge {
        points: [[0.; 2]; 4],
        count: 0,
    }; MAX_EDGES];
    let edge_len = edges(commands, m, &mut edge_buf)?;
    let edges = &edge_buf[..edge_len];
    let (mut at, mut cut) = ([0f32; 2], [0f32; 2]);
    for axis in 0..2 {
        let Some((low, high)) = widest_gap(edges, axis) else {
            continue;
        };
        let kept = low.ceil() + reach + 1.;
        let length = (high.floor() - reach - 1. - kept).floor();
        if length >= SHORTEST_CUT {
            (at[axis], cut[axis]) = (kept, length);
        }
    }
    if cut == [0.; 2] {
        return None;
    }
    Some(Slices { matrix: m, at, cut })
}
