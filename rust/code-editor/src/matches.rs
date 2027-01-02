use crate::buffer::{CodeBuffer, CodeChange};
use crate::range::NsRange;
use crate::text::{composed, units};

#[derive(Clone, Debug, PartialEq, Eq)]
struct PreparedQuery {
    wanted: String,
    inside: bool,
    multiline: bool,
    whole_characters: bool,
    ascii_plain: bool,
}

impl PreparedQuery {
    fn new(query: &str, whole_characters: bool) -> Self {
        let query_units = units(query);
        let wanted = key(&query_units);
        let ascii_plain = !wanted.is_empty()
            && wanted.bytes().all(|byte| byte < 128 && !byte.is_ascii_uppercase() && byte != 10 && byte != 13);
        Self {
            wanted,
            inside: match query_units.as_slice() {
                &[lead @ 0xD800..=0xDBFF, trail, ..] => composed(&[97, lead, trail], 1).start == 0,
                &[first, ..] => composed(&[97, first], 1).start == 0,
                [] => false,
            },
            multiline: query_units.contains(&10),
            whole_characters,
            ascii_plain,
        }
    }
}

/// The places of a search text in a buffer, found without regard to case.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CodeMatches {
    query: String,
    prepared: PreparedQuery,
    ranges: Vec<NsRange>,
}

/// The few letters whose case folding is not their lower case.
fn push_folded(out: &mut String, letter: char) {
    let folded: &'static str = match letter {
        'ß' => "ss",
        'ς' => "σ",
        'ſ' => "s",
        '\u{b5}' => "\u{3bc}",
        '\u{1f0}' => "\u{6a}\u{30c}",
        '\u{345}' => "\u{3b9}",
        '\u{390}' => "\u{3b9}\u{308}\u{301}",
        '\u{3b0}' => "\u{3c5}\u{308}\u{301}",
        '\u{3d0}' => "\u{3b2}",
        '\u{3d1}' => "\u{3b8}",
        '\u{3d5}' => "\u{3c6}",
        '\u{3d6}' => "\u{3c0}",
        '\u{3f0}' => "\u{3ba}",
        '\u{3f1}' => "\u{3c1}",
        '\u{3f5}' => "\u{3b5}",
        '\u{1c80}' => "\u{432}",
        '\u{1c81}' => "\u{434}",
        '\u{1c82}' => "\u{43e}",
        '\u{1c83}' => "\u{441}",
        '\u{1c84}' => "\u{442}",
        '\u{1c85}' => "\u{442}",
        '\u{1c86}' => "\u{44a}",
        '\u{1c87}' => "\u{463}",
        '\u{1c88}' => "\u{a64b}",
        '\u{1e96}' => "\u{68}\u{331}",
        '\u{1e97}' => "\u{74}\u{308}",
        '\u{1e98}' => "\u{77}\u{30a}",
        '\u{1e99}' => "\u{79}\u{30a}",
        '\u{1e9a}' => "\u{61}\u{2be}",
        '\u{1e9b}' => "\u{1e61}",
        '\u{1f50}' => "\u{3c5}\u{313}",
        '\u{1f52}' => "\u{3c5}\u{313}\u{300}",
        '\u{1f54}' => "\u{3c5}\u{313}\u{301}",
        '\u{1f56}' => "\u{3c5}\u{313}\u{342}",
        '\u{1f80}' => "\u{1f00}\u{3b9}",
        '\u{1f81}' => "\u{1f01}\u{3b9}",
        '\u{1f82}' => "\u{1f02}\u{3b9}",
        '\u{1f83}' => "\u{1f03}\u{3b9}",
        '\u{1f84}' => "\u{1f04}\u{3b9}",
        '\u{1f85}' => "\u{1f05}\u{3b9}",
        '\u{1f86}' => "\u{1f06}\u{3b9}",
        '\u{1f87}' => "\u{1f07}\u{3b9}",
        '\u{1f90}' => "\u{1f20}\u{3b9}",
        '\u{1f91}' => "\u{1f21}\u{3b9}",
        '\u{1f92}' => "\u{1f22}\u{3b9}",
        '\u{1f93}' => "\u{1f23}\u{3b9}",
        '\u{1f94}' => "\u{1f24}\u{3b9}",
        '\u{1f95}' => "\u{1f25}\u{3b9}",
        '\u{1f96}' => "\u{1f26}\u{3b9}",
        '\u{1f97}' => "\u{1f27}\u{3b9}",
        '\u{1fa0}' => "\u{1f60}\u{3b9}",
        '\u{1fa1}' => "\u{1f61}\u{3b9}",
        '\u{1fa2}' => "\u{1f62}\u{3b9}",
        '\u{1fa3}' => "\u{1f63}\u{3b9}",
        '\u{1fa4}' => "\u{1f64}\u{3b9}",
        '\u{1fa5}' => "\u{1f65}\u{3b9}",
        '\u{1fa6}' => "\u{1f66}\u{3b9}",
        '\u{1fa7}' => "\u{1f67}\u{3b9}",
        '\u{1fb2}' => "\u{1f70}\u{3b9}",
        '\u{1fb3}' => "\u{3b1}\u{3b9}",
        '\u{1fb4}' => "\u{3ac}\u{3b9}",
        '\u{1fb6}' => "\u{3b1}\u{342}",
        '\u{1fb7}' => "\u{3b1}\u{342}\u{3b9}",
        '\u{1fbe}' => "\u{3b9}",
        '\u{1fc2}' => "\u{1f74}\u{3b9}",
        '\u{1fc3}' => "\u{3b7}\u{3b9}",
        '\u{1fc4}' => "\u{3ae}\u{3b9}",
        '\u{1fc6}' => "\u{3b7}\u{342}",
        '\u{1fc7}' => "\u{3b7}\u{342}\u{3b9}",
        '\u{1fd2}' => "\u{3b9}\u{308}\u{300}",
        '\u{1fd3}' => "\u{3b9}\u{308}\u{301}",
        '\u{1fd6}' => "\u{3b9}\u{342}",
        '\u{1fd7}' => "\u{3b9}\u{308}\u{342}",
        '\u{1fe2}' => "\u{3c5}\u{308}\u{300}",
        '\u{1fe3}' => "\u{3c5}\u{308}\u{301}",
        '\u{1fe4}' => "\u{3c1}\u{313}",
        '\u{1fe6}' => "\u{3c5}\u{342}",
        '\u{1fe7}' => "\u{3c5}\u{308}\u{342}",
        '\u{1ff2}' => "\u{1f7c}\u{3b9}",
        '\u{1ff3}' => "\u{3c9}\u{3b9}",
        '\u{1ff4}' => "\u{3ce}\u{3b9}",
        '\u{1ff6}' => "\u{3c9}\u{342}",
        '\u{1ff7}' => "\u{3c9}\u{342}\u{3b9}",
        'ŉ' => "\u{2bc}n",
        '\u{587}' => "եւ",
        '\u{fb00}' => "ff",
        '\u{fb01}' => "fi",
        '\u{fb02}' => "fl",
        '\u{fb03}' => "ffi",
        '\u{fb04}' => "ffl",
        '\u{fb05}' | '\u{fb06}' => "st",
        '\u{fb13}' => "մն",
        '\u{fb14}' => "մե",
        '\u{fb15}' => "մի",
        '\u{fb16}' => "վն",
        '\u{fb17}' => "մխ",
        _ => "",
    };
    if folded.is_empty() {
        out.push(letter);
    } else {
        out.push_str(folded);
    }
}

/// A composed character sequence without case, in one canonical form, so that `é` and `e` with an accent are one.
fn key(units: &[u16]) -> String {
    let mut folded = String::with_capacity(units.len());
    for letter in char::decode_utf16(units.iter().copied()) {
        for lower in letter.unwrap_or('\u{FFFD}').to_lowercase() {
            push_folded(&mut folded, lower);
        }
    }
    loom_strings::canonical(&folded).into_owned()
}

impl CodeMatches {
    pub const LIMIT: usize = 5000;

    pub fn new(query: &str, buffer: &CodeBuffer) -> Self {
        Self::search(query, buffer, false)
    }

    pub(crate) fn search(query: &str, buffer: &CodeBuffer, whole_characters: bool) -> Self {
        let prepared = PreparedQuery::new(query, whole_characters);
        let ranges = Self::find(&prepared, buffer.units(), 0, buffer.length());
        Self { query: query.to_string(), prepared, ranges }
    }

    pub fn query(&self) -> &str {
        &self.query
    }

    pub fn ranges(&self) -> &[NsRange] {
        &self.ranges
    }

    /// Searches only the lines a change touched, and moves the matches after it.
    pub fn replace(&mut self, change: CodeChange, buffer: &CodeBuffer) {
        if self.ranges.len() >= Self::LIMIT || self.prepared.multiline {
            self.ranges = Self::find(&self.prepared, buffer.units(), 0, buffer.length());
            return;
        }
        let lines = buffer.lines();
        let last = lines.line(change.location + change.inserted);
        let delta = change.inserted as i64 - change.removed as i64;
        let start = lines.offset(lines.line(change.location));
        let end = if last < lines.line_count() { lines.offset(last + 1) } else { buffer.length() };
        let first = self.ranges.partition_point(|range| range.location < start);
        let next = self.ranges.partition_point(|range| (range.location as i64) < end as i64 - delta);
        let found = Self::find(&self.prepared, buffer.units(), start, end);
        let count = found.len();
        self.ranges.splice(first..next.max(first), found);
        if delta != 0 {
            for range in &mut self.ranges[first + count..] {
                range.location = (range.location as i64 + delta) as usize;
            }
        }
        self.ranges.truncate(Self::LIMIT);
    }

    fn find(prepared: &PreparedQuery, text: &[u16], from: usize, to: usize) -> Vec<NsRange> {
        let mut found = Vec::new();
        let mut start = from;
        while !prepared.wanted.is_empty() && found.len() < Self::LIMIT {
            let Some(range) = search(text, prepared, start, to) else { break };
            found.push(range);
            start = range.max();
        }
        found
    }
}

/// The first place at or after `from` where the composed character sequences of the text hold `wanted`. A search that
/// begins with a mark may begin inside a character, after its base letter.
const LANES: usize = 16;

#[inline(always)]
fn ascii_pair(byte: u8) -> (u16, u16) {
    let low = u16::from(byte);
    let high = if byte.is_ascii_lowercase() { u16::from(byte - 32) } else { low };
    (low, high)
}

#[inline(always)]
fn chunk_all_ascii(chunk: &[u16; LANES]) -> bool {
    let mut bits = 0u16;
    for &unit in chunk {
        bits |= unit;
    }
    bits < 128
}

#[inline(always)]
fn matches_ascii_plain(slice: &[u16], wanted: &[u8]) -> bool {
    for (&unit, &byte) in slice.iter().zip(wanted) {
        let (low, high) = ascii_pair(byte);
        if unit != low && unit != high {
            return false;
        }
    }
    true
}

#[inline(always)]
fn search_at(text: &[u16], query: &PreparedQuery, at: usize, from: usize, to: usize) -> Option<NsRange> {
    let wanted = &query.wanted;
    let first = wanted.as_bytes()[0];
    let is_plain = text[at] < 128 && at + 1 < to && text[at + 1] < 0x300;
    if is_plain && first < 128 && (text[at] as u8).to_ascii_lowercase() != first {
        return None;
    }
    if text[at] != 10
        && (at == from || text[at - 1] < 0x300)
        && let Some(found) = plain_match(&text[at..to], wanted.as_bytes())
    {
        return found.then(|| NsRange::new(at, wanted.len()));
    }
    let range = composed(&text[..to], at);
    if range.start < at && !query.inside && at > from {
        return None;
    }
    let start = if query.whole_characters { range.start } else { at };
    matches_at(text, query, at, to).map(|stop| NsRange::new(start, stop - start))
}

fn search_ascii(text: &[u16], query: &PreparedQuery, from: usize, to: usize) -> Option<NsRange> {
    let wanted = query.wanted.as_bytes();
    let len = wanted.len();
    let (first_lo, first_hi) = ascii_pair(wanted[0]);
    let (last_lo, last_hi) = ascii_pair(wanted[len - 1]);
    let mut at = from;
    let mut ascii_end = from;
    while at < to {
        if let Some(need_end) = at.checked_add(len + LANES).filter(|&end| end <= to) {
            if ascii_end < need_end {
                let mut scan = ascii_end.max(at);
                while scan + LANES <= to && scan < need_end {
                    let Some(chunk) = text[scan..].first_chunk::<LANES>() else {
                        break;
                    };
                    if !chunk_all_ascii(chunk) {
                        break;
                    }
                    scan += LANES;
                }
                ascii_end = scan;
            }
            if ascii_end >= need_end
                && let Some(starts) = text[at..].first_chunk::<LANES>()
                && let Some(ends) = text[at + len - 1..].first_chunk::<LANES>()
            {
                let mut mask = 0u16;
                for i in 0..LANES {
                    let c = starts[i];
                    let e = ends[i];
                    let hit = ((c == first_lo) | (c == first_hi)) & ((e == last_lo) | (e == last_hi));
                    mask |= u16::from(hit) << i;
                }
                while mask != 0 {
                    let i = mask.trailing_zeros() as usize;
                    mask &= mask - 1;
                    let pos = at + i;
                    if matches_ascii_plain(&text[pos..pos + len], wanted) {
                        if pos == from || text[pos - 1] < 0x300 {
                            return Some(NsRange::new(pos, len));
                        }
                        if let Some(found) = search_at(text, query, pos, from, to) {
                            return Some(found);
                        }
                    }
                }
                at += LANES;
                continue;
            }
        }
        if let Some(found) = search_at(text, query, at, from, to) {
            return Some(found);
        }
        at += 1;
    }
    None
}

fn search(text: &[u16], query: &PreparedQuery, from: usize, to: usize) -> Option<NsRange> {
    if query.ascii_plain {
        return search_ascii(text, query, from, to);
    }
    (from..to).find_map(|at| search_at(text, query, at, from, to))
}

fn plain_match(text: &[u16], wanted: &[u8]) -> Option<bool> {
    let next = text.get(wanted.len()).copied().unwrap_or(0);
    if next >= 0x300 {
        return None;
    }
    for (index, &letter) in wanted.iter().enumerate() {
        let Some(&unit) = text.get(index) else { return None };
        if unit >= 128 || letter >= 128 || unit == 13 {
            return None;
        }
        if (unit as u8).to_ascii_lowercase() != letter {
            return text.get(index + 1).is_some_and(|&next| next < 0x300).then_some(false);
        }
    }
    Some(true)
}

fn matches_at(text: &[u16], query: &PreparedQuery, at: usize, to: usize) -> Option<usize> {
    let wanted = query.wanted.as_str();
    let mut index = at;
    let mut seen = String::new();
    while index < to {
        let end = composed(&text[..to], index).end.max(index + 1).min(to);
        if let Some(joiner) = text[index..end].iter().position(|&unit| unit == 0x200D).filter(|&place| place > 0) {
            if format!("{seen}{}", key(&text[index..index + joiner])) == wanted {
                return Some(if query.whole_characters { end } else { index + joiner });
            }
        }
        seen.push_str(&key(&text[index..end]));
        if seen == wanted {
            return Some(end);
        }
        if !wanted.starts_with(&seen) {
            return None;
        }
        index = end;
    }
    None
}

#[cfg(test)]
mod tests {
    use super::{NsRange, PreparedQuery, search, search_at};

    fn scalar_find(prepared: &PreparedQuery, text: &[u16], from: usize, to: usize) -> Vec<NsRange> {
        let mut found = Vec::new();
        let mut start = from;
        while !prepared.wanted.is_empty() && found.len() < super::CodeMatches::LIMIT {
            let Some(range) = (start..to).find_map(|at| search_at(text, prepared, at, start, to)) else { break };
            found.push(range);
            start = range.max();
        }
        found
    }

    fn fast_find(prepared: &PreparedQuery, text: &[u16], from: usize, to: usize) -> Vec<NsRange> {
        let mut found = Vec::new();
        let mut start = from;
        while !prepared.wanted.is_empty() && found.len() < super::CodeMatches::LIMIT {
            let Some(range) = search(text, prepared, start, to) else { break };
            found.push(range);
            start = range.max();
        }
        found
    }

    #[test]
    fn ascii_fast_path_matches_scalar_reference() {
        let samples = [
            "",
            "a",
            "A",
            "ab",
            "aB",
            "abcdEFGHijklMNOPqrstUVWXyz0123456789_- \t",
            "aaaaAAAAaaaaAAAAaaaaAAAAaaaaAAAAaaaaAAAA",
            "a\r\nb\nc\rd\r\nab\r\n",
            "prefix e\u{301} middle TOTAL total ToTaL suffix ß 😀\u{200D}💻 ﬓ end",
            "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\u{0301}TotalTotalTotal\u{0301}yyyyyyyyyyyyyyyy",
            "0123456789abcdef\u{f860}TOTAL0123456789abcdefTOTAL",
            "0123456789abcdef\r\nTOTAL\r\n0123456789abcdefTOTAL",
        ];
        let queries = [
            "a",
            "A",
            "z",
            "ab",
            "TOTAL",
            "total",
            "tOtAl",
            "0123456789abcdef",
            "0123456789abcdefT",
            "aaaaAAAAaaaaAAAA",
            "e",
            "ss",
            "fi",
            " ",
            "\t",
            "\n",
            "\r\n",
            "a\nb",
            "é",
            "🏽",
        ];
        for text in samples {
            let units: Vec<u16> = text.encode_utf16().collect();
            for query in queries {
                for whole in [false, true] {
                    let prepared = PreparedQuery::new(query, whole);
                    assert_eq!(
                        fast_find(&prepared, &units, 0, units.len()),
                        scalar_find(&prepared, &units, 0, units.len()),
                        "{query:?} whole={whole} text={text:?}"
                    );
                    if units.len() > 2 {
                        for from in [1, units.len() / 2, units.len() - 1] {
                            let to = units.len();
                            assert_eq!(
                                fast_find(&prepared, &units, from, to),
                                scalar_find(&prepared, &units, from, to),
                                "{query:?} whole={whole} from={from} text={text:?}"
                            );
                            if from < to {
                                assert_eq!(
                                    search(&units, &prepared, 0, to - 1),
                                    (0..to - 1).find_map(|at| search_at(&units, &prepared, at, 0, to - 1)),
                                    "{query:?} whole={whole} to={} text={text:?}",
                                    to - 1
                                );
                            }
                        }
                    }
                }
            }
        }
        let mut seed = 0x9E37_79B9_7F4A_7C15u64;
        let mut next = || {
            seed = seed.wrapping_mul(6_364_136_223_846_793_005).wrapping_add(1_442_695_040_888_963_407);
            seed >> 33
        };
        let alphabet: &[u16] = &[
            b'a' as u16, b'A' as u16, b'b' as u16, b'B' as u16, b'c' as u16, b'_' as u16, b' ' as u16,
            b'\r' as u16, b'\n' as u16, 0x00DF, 0x0301, 0xFB01, 0xF860, 0x200D, 0xD83D, 0xDC4D,
        ];
        for round in 0..2000 {
            let len = (next() % 96) as usize;
            let ascii_only = round % 2 == 0;
            let pool = if ascii_only { &alphabet[..9] } else { alphabet };
            let text: Vec<u16> = (0..len).map(|_| pool[(next() as usize) % pool.len()]).collect();
            let qlen = [1, 2, 3, 15, 16, 17, 31, 32, 33][(next() as usize) % 9];
            let qbytes: String = (0..qlen)
                .map(|_| (b'a' + (next() % 3) as u8) as char)
                .collect();
            let qtext = if round % 3 == 0 { qbytes.to_ascii_uppercase() } else { qbytes };
            let from = if len == 0 { 0 } else { (next() as usize) % len };
            let to = from + if from == len { 0 } else { (next() as usize) % (len - from + 1) };
            for whole in [false, true] {
                let prepared = PreparedQuery::new(&qtext, whole);
                assert_eq!(
                    fast_find(&prepared, &text, from, to),
                    scalar_find(&prepared, &text, from, to),
                    "round={round} q={qtext:?} whole={whole} from={from} to={to}"
                );
            }
        }
    }
}
