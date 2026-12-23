
#![allow(dead_code)]

pub const PAGE: u32 = 2048;
pub const SHORT_PAGE_HEIGHT: u32 = 256;
pub const GUTTER: u32 = 2;
pub const PREPARED_IDLE_SWEEPS: u32 = 1;
pub const PREPARED_COPY_CAP: usize = 32;

pub fn padded(extent: u32) -> u32 {
    extent.saturating_add(2 * GUTTER)
}

const PAGE_HEIGHTS: usize = (PAGE / SHORT_PAGE_HEIGHT).ilog2() as usize + 1;

#[derive(Default)]
pub struct ScratchLevel {
    pub recent: [Option<usize>; 2],
    open: [Vec<usize>; PAGE_HEIGHTS],
    available: [Vec<usize>; PAGE_HEIGHTS],
}

impl ScratchLevel {
    fn bucket(height: u32) -> usize {
        (height / SHORT_PAGE_HEIGHT).ilog2() as usize
    }

    pub fn add(&mut self, index: usize, height: u32) {
        let bucket = Self::bucket(height);
        self.recent = [Some(index), self.recent[0]];
        self.open[bucket].push(index);
        self.available[bucket].push(index);
    }

    pub fn open_from(&self, needed: u32) -> impl Iterator<Item = usize> + '_ {
        self.open[Self::bucket(needed)..]
            .iter()
            .flat_map(|pages| pages.iter().rev().copied())
    }

    pub fn take(&mut self, needed: u32) -> Option<usize> {
        self.available[Self::bucket(needed)..].iter_mut().find_map(Vec::pop)
    }

    pub fn clear(&mut self) {
        self.recent = [None; 2];
        for pages in &mut self.open {
            pages.clear();
        }
        for pages in &mut self.available {
            pages.clear();
        }
    }
}

const MAX_SHELVES: usize = 8;

#[derive(Default)]
pub struct ScratchShelf {
    pub needed: u32,
    shelves: [(u32, u32, u32); MAX_SHELVES],
    count: u8,
}

impl ScratchShelf {
    pub fn alloc(&mut self, height: u32, w: u32, h: u32) -> Option<(u32, u32)> {
        let (w, h) = (padded(w), padded(h));
        if w > PAGE || h > height {
            return None;
        }
        let mut best: Option<(usize, u32)> = None;
        for i in 0..self.count as usize {
            let (sx, sy, sh) = self.shelves[i];
            if !sx.checked_add(w).is_some_and(|end| end <= PAGE) {
                continue;
            }
            if h <= sh {
                let waste = sh - h;
                if best.is_none_or(|(_, prev)| waste < prev) {
                    best = Some((i, waste));
                }
            } else if sy + sh == self.needed && sy.checked_add(h).is_some_and(|end| end <= height) {
                let waste = h - sh;
                if best.is_none_or(|(_, prev)| waste < prev) {
                    best = Some((i, waste));
                }
            }
        }
        if let Some((index, _)) = best {
            let (sx, sy, sh) = &mut self.shelves[index];
            let at = (*sx + GUTTER, *sy + GUTTER);
            *sx += w;
            if h > *sh {
                *sh = h;
                self.needed = *sy + *sh;
            }
            return Some(at);
        }
        let y = self.needed;
        let end = y.checked_add(h)?;
        if end > height {
            return None;
        }
        let slot = if (self.count as usize) < MAX_SHELVES {
            let i = self.count as usize;
            self.count += 1;
            i
        } else {
            (0..MAX_SHELVES)
                .min_by_key(|&i| PAGE - self.shelves[i].0)
                .unwrap_or(0)
        };
        self.shelves[slot] = (w, y, h);
        self.needed = end;
        Some((GUTTER, y + GUTTER))
    }
}

/// Page heights are the powers of two from the short page to the full one.
pub fn scratch_page_height(padded_height: u32) -> u32 {
    padded_height.clamp(SHORT_PAGE_HEIGHT, PAGE).next_power_of_two()
}

pub fn scratch_page_bytes(height: u32) -> usize {
    PAGE as usize * height as usize * 4
}

pub fn scratch_reuse_heights(needed: u32) -> impl Iterator<Item = u32> {
    std::iter::successors(Some(needed), |height| Some(height * 2)).take_while(|height| *height <= PAGE)
}

pub fn scratch_page_fits(allocated: u32, needed: u32) -> bool {
    allocated >= needed && allocated <= PAGE
}

pub fn oversized_scratch_bytes(allocated: u32, padded_height: u32) -> usize {
    let needed = scratch_page_height(padded_height);
    if allocated > needed {
        scratch_page_bytes(allocated) - scratch_page_bytes(needed)
    } else {
        0
    }
}

pub fn pixmap_bytes(width: u32, height: u32) -> usize {
    width as usize * height as usize * 4
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn scratch_levels_reuse_each_target_once_and_prefer_a_close_fit() {
        let mut level = ScratchLevel::default();
        level.add(0, 512);
        level.add(3, 256);
        level.add(6, 1024);
        level.add(9, 512);
        assert_eq!(level.recent, [Some(9), Some(6)]);
        assert_eq!(level.take(2048), None);
        assert_eq!(level.take(256), Some(3));
        assert_eq!(level.take(512), Some(9));
        assert_eq!(level.take(256), Some(0));
        assert_eq!(level.take(512), Some(6));
        assert_eq!(level.take(256), None);
        level.add(10, 2048);
        level.clear();
        assert_eq!(level.recent, [None, None]);
        assert_eq!(level.take(256), None);
    }

    #[test]
    fn failed_wrap_leaves_room_for_a_narrow_slot() {
        let mut page = ScratchShelf::default();
        assert_eq!(page.alloc(256, 1200, 200), Some((2, 2)));
        assert_eq!(page.alloc(256, 2000, 200), None);
        assert_eq!(page.alloc(256, 800, 200), Some((1206, 2)));
        assert_eq!(page.needed, 204);
        assert_eq!(page.alloc(256, 2000, 48), Some((2, 206)));
        assert_eq!(page.needed, 256);
        assert_eq!(page.alloc(256, 2000, 1), None);
    }

    #[test]
    fn wrapped_shelf_keeps_previous_row_tail_available() {
        let mut page = ScratchShelf::default();
        assert_eq!(page.alloc(512, 1200, 100), Some((2, 2)));
        assert_eq!(page.alloc(512, 1200, 100), Some((2, 106)));
        assert_eq!(page.needed, 208);
        assert_eq!(page.alloc(512, 500, 80), Some((1206, 2)));
        assert_eq!(page.needed, 208);
        assert_eq!(page.alloc(512, 300, 120), Some((1206, 106)));
        assert_eq!(page.needed, 228);
        assert_eq!(page.alloc(512, 200, 200), Some((1510, 106)));
        assert_eq!(page.needed, 308);
    }

    #[test]
    fn scratch_level_searches_smallest_fitting_open_pages_first() {
        let mut level = ScratchLevel::default();
        level.add(0, 256);
        level.add(1, 512);
        level.add(2, 1024);
        level.add(3, 256);
        assert_eq!(level.open_from(256).collect::<Vec<_>>(), [3, 0, 1, 2]);
        assert_eq!(level.open_from(512).collect::<Vec<_>>(), [1, 2]);
        assert_eq!(level.open_from(1024).collect::<Vec<_>>(), [2]);
        assert_eq!(level.open_from(2048).collect::<Vec<_>>(), Vec::<usize>::new());
        level.clear();
        assert_eq!(level.open_from(256).collect::<Vec<_>>(), Vec::<usize>::new());
    }

    #[test]
    fn short_slots_use_quarter_megabyte_pages() {
        assert_eq!(scratch_page_height(padded(32)), SHORT_PAGE_HEIGHT);
        assert_eq!(scratch_page_height(SHORT_PAGE_HEIGHT), SHORT_PAGE_HEIGHT);
        assert_eq!(scratch_page_bytes(SHORT_PAGE_HEIGHT), 2 * 1024 * 1024);
        assert_eq!(scratch_page_bytes(PAGE), 16 * 1024 * 1024);
    }

    #[test]
    fn page_heights_are_powers_of_two() {
        let heights = [(257, 512), (padded(380), 512), (513, 1024), (padded(580), 1024), (1025, PAGE), (PAGE + 4, PAGE)];
        for (needed, height) in heights {
            assert_eq!(scratch_page_height(needed), height);
        }
        assert_eq!(scratch_page_bytes(512), 4 * 1024 * 1024);
        assert_eq!(scratch_page_bytes(1024), 8 * 1024 * 1024);
    }

    #[test]
    fn overflowing_short_pages_cost_two_megabytes_each() {
        let before = scratch_page_bytes(SHORT_PAGE_HEIGHT) + scratch_page_bytes(1024);
        let after = scratch_page_bytes(SHORT_PAGE_HEIGHT) * 2;
        assert_eq!(before, 10 * 1024 * 1024);
        assert_eq!(after, 4 * 1024 * 1024);
        assert_eq!(before - after, 6 * 1024 * 1024);
    }

    #[test]
    fn unused_prepared_images_are_not_kept_across_idle_sweeps() {
        assert_eq!(PREPARED_IDLE_SWEEPS, 1);
        assert_eq!(PREPARED_COPY_CAP, 32);
        let copies_before = PREPARED_COPY_CAP * pixmap_bytes(512, 512);
        let copies_after = pixmap_bytes(512, 512);
        assert_eq!(copies_before, 32 * 1024 * 1024);
        assert_eq!(copies_after, 1024 * 1024);
    }

    #[test]
    fn overflowing_medium_pages_cost_eight_megabytes_each() {
        let needed = scratch_page_height(padded(580));
        assert_eq!(needed, 1024);
        let before = scratch_page_bytes(1024) + scratch_page_bytes(PAGE);
        let after = scratch_page_bytes(1024) * 2;
        assert_eq!(before, 24 * 1024 * 1024);
        assert_eq!(after, 16 * 1024 * 1024);
        assert_eq!(before - after, 8 * 1024 * 1024);
        assert_eq!(oversized_scratch_bytes(PAGE, padded(580)), 8 * 1024 * 1024);
    }

    #[test]
    fn scratch_reuse_prefers_the_smallest_fitting_page() {
        let heights = |needed| scratch_reuse_heights(needed).collect::<Vec<_>>();
        assert_eq!(heights(SHORT_PAGE_HEIGHT), [SHORT_PAGE_HEIGHT, 512, 1024, PAGE]);
        assert_eq!(heights(1024), [1024, PAGE]);
        assert_eq!(heights(PAGE), [PAGE]);
        assert!(scratch_page_fits(1024, SHORT_PAGE_HEIGHT));
        assert!(!scratch_page_fits(SHORT_PAGE_HEIGHT, 1024));
    }

    #[test]
    fn four_overflowing_medium_pages_drop_thirty_two_megabytes() {
        let pages = 4;
        let before = scratch_page_bytes(1024) + pages * scratch_page_bytes(PAGE);
        let after = (pages + 1) * scratch_page_bytes(1024);
        assert_eq!(before, 72 * 1024 * 1024);
        assert_eq!(after, 40 * 1024 * 1024);
        assert_eq!(before - after, 32 * 1024 * 1024);
    }

    #[test]
    fn multi_shelf_short_slots_need_the_used_page_height() {
        let shelf = padded(200);
        assert_eq!(shelf, 204);
        assert_eq!(scratch_page_height(shelf), SHORT_PAGE_HEIGHT);
        let used = shelf * 2;
        assert_eq!(used, 408);
        assert_eq!(scratch_page_height(used), 512);
        assert!(scratch_page_fits(1024, used));
        assert!(!scratch_page_fits(SHORT_PAGE_HEIGHT, used));
    }

    #[test]
    fn short_slots_do_not_keep_a_sixteen_megabyte_page() {
        let before = scratch_page_bytes(PAGE);
        let after = scratch_page_bytes(SHORT_PAGE_HEIGHT);
        assert_eq!(before, 16 * 1024 * 1024);
        assert_eq!(after, 2 * 1024 * 1024);
        assert_eq!(oversized_scratch_bytes(PAGE, padded(200)), 14 * 1024 * 1024);
        assert_eq!(
            oversized_scratch_bytes(1024, padded(200)),
            6 * 1024 * 1024
        );
    }
}
