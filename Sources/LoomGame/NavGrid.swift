import Foundation

public struct LoomNavShape: Hashable {
    public enum Kind: UInt8 { case circle, box }

    public static let coordinateLimit: Float = 1e6
    public static let sizeLimit: Float = 1e5

    public let kind: Kind
    public let x: Float
    public let z: Float
    public let halfWidth: Float
    public let halfDepth: Float
    public let degrees: Float
    let cosine: Float
    let sine: Float
    let extentX: Float
    let extentZ: Float

    public init?(circleX x: Float, z: Float, radius: Float) {
        guard Self.valid(x, z), radius.isFinite, radius > 0, radius <= Self.sizeLimit else { return nil }
        kind = .circle
        self.x = x
        self.z = z
        halfWidth = radius
        halfDepth = radius
        degrees = 0
        cosine = 1
        sine = 0
        extentX = radius
        extentZ = radius
    }

    public init?(boxX x: Float, z: Float, width: Float, depth: Float, degrees turn: Float = 0) {
        guard Self.valid(x, z), width.isFinite, depth.isFinite, width > 0, depth > 0, width <= 2 * Self.sizeLimit, depth <= 2 * Self.sizeLimit,
              turn.isFinite, abs(turn) <= 1e6 else { return nil }
        var angle = turn.truncatingRemainder(dividingBy: 360)
        if angle < 0 { angle += 360 }
        kind = .box
        self.x = x
        self.z = z
        halfWidth = width * 0.5
        halfDepth = depth * 0.5
        degrees = angle
        switch angle {
        case 0: (cosine, sine) = (1, 0)
        case 90: (cosine, sine) = (0, 1)
        case 180: (cosine, sine) = (-1, 0)
        case 270: (cosine, sine) = (0, -1)
        default:
            let radians = Double(angle) * .pi / 180
            (cosine, sine) = (Float(cos(radians)), Float(sin(radians)))
        }
        extentX = abs(cosine) * halfWidth + abs(sine) * halfDepth
        extentZ = abs(sine) * halfWidth + abs(cosine) * halfDepth
    }

    static func valid(_ x: Float, _ z: Float) -> Bool {
        x.isFinite && z.isFinite && abs(x) <= coordinateLimit && abs(z) <= coordinateLimit
    }

    public static func == (a: LoomNavShape, b: LoomNavShape) -> Bool {
        a.kind == b.kind && a.x == b.x && a.z == b.z && a.halfWidth == b.halfWidth && a.halfDepth == b.halfDepth && a.degrees == b.degrees
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(kind)
        hasher.combine(x)
        hasher.combine(z)
        hasher.combine(halfWidth)
        hasher.combine(halfDepth)
        hasher.combine(degrees)
    }

    @inline(__always)
    public func distance(x px: Float, z pz: Float) -> Float {
        let dx = px - x, dz = pz - z
        if kind == .circle { return (dx * dx + dz * dz).squareRoot() - halfWidth }
        let lx = abs(dx * cosine - dz * sine) - halfWidth
        let lz = abs(dx * sine + dz * cosine) - halfDepth
        let ox = max(lx, 0), oz = max(lz, 0)
        return (ox * ox + oz * oz).squareRoot() + min(max(lx, lz), 0)
    }
}

public struct LoomNavPath: Equatable {
    public var points: [SIMD2<Float>]
    public var reached: Bool
}

struct LoomNavCellRect {
    var i0: Int, j0: Int, i1: Int, j1: Int
    var isEmpty: Bool { i0 > i1 || j0 > j1 }
    var count: Int { isEmpty ? 0 : (i1 - i0 + 1) * (j1 - j0 + 1) }

    func intersection(_ other: LoomNavCellRect) -> LoomNavCellRect {
        LoomNavCellRect(i0: max(i0, other.i0), j0: max(j0, other.j0), i1: min(i1, other.i1), j1: min(j1, other.j1))
    }
}

private extension LoomNavShape {
    func interval(from a: SIMD2<Double>, delta: SIMD2<Double>, radius: Double, opening: Bool) -> Range<Double>? {
        let c = Double(cosine), s = Double(sine)
        let x = a.x - Double(self.x), z = a.y - Double(self.z)
        let px = x * c - z * s, pz = x * s + z * c
        let dx = delta.x * c - delta.y * s, dz = delta.x * s + delta.y * c
        let w = Double(halfWidth), h = Double(halfDepth)

        func disk(_ x: Double, _ z: Double, _ r: Double) -> Range<Double>? {
            let lengthSquared = dx * dx + dz * dz
            let cross = x * dz - z * dx
            let discriminant = r * r * lengthSquared - cross * cross
            guard discriminant > 0 else { return nil }
            let projection = -(x * dx + z * dz), span = discriminant.squareRoot()
            let low = max(0, (projection - span) / lengthSquared)
            let high = min(1, (projection + span) / lengthSquared)
            return low < high ? low..<high : nil
        }

        @inline(__always) func clip(_ part: Range<Double>, _ p: Double, _ d: Double, _ extent: Double) -> Range<Double>? {
            if d == 0 { return (opening ? abs(p) <= extent : abs(p) < extent) ? part : nil }
            let a = (-extent - p) / d, b = (extent - p) / d
            let low = max(part.lowerBound, min(a, b)), high = min(part.upperBound, max(a, b))
            return low < high ? low..<high : nil
        }

        func box(_ width: Double, _ depth: Double) -> Range<Double>? {
            clip(0..<1, px, dx, width).flatMap { clip($0, pz, dz, depth) }
        }

        if kind == .circle {
            let r = opening ? w - radius : w + radius
            return r > 0 ? disk(px, pz, r) : nil
        }
        if opening {
            guard w >= radius, h >= radius else { return nil }
            return box(w - radius, h - radius)
        }
        if radius == 0 { return box(w, h) }
        guard let bounds = box(w + radius, h + radius) else { return nil }
        @inline(__always) func join(_ a: Range<Double>?, _ b: Range<Double>?) -> Range<Double>? {
            guard let a, let b else { return a ?? b }
            return min(a.lowerBound, b.lowerBound)..<max(a.upperBound, b.upperBound)
        }
        let sides = join(box(w + radius, h), box(w, h + radius))
        if sides == bounds { return bounds }
        let near = join(disk(px - w, pz - h, radius), disk(px - w, pz + h, radius))
        let far = join(disk(px + w, pz - h, radius), disk(px + w, pz + h, radius))
        return join(sides, join(near, far))
    }
}

public final class LoomNavGrid {
    public static let bucketSpan = 8
    public static let radiusCells: Float = 4
    static let diagonalStep: Float = 1.4142135
    static let neighbours: [(Int, Int)] = [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, 1), (1, -1), (-1, -1)]

    public let originX: Float
    public let originZ: Float
    public let sizeX: Float
    public let sizeZ: Float
    public let cell: Float
    public let columns: Int
    public let rows: Int
    public let maxRadius: Float
    public let shapeCellBudget: Int
    let cap: Float
    private let sampleWidthX: Float
    private let sampleWidthZ: Float
    private let exactInvCell: Float
    private let columnShift: Int
    private let columnMask: Int

    public private(set) var blocked: [LoomNavShape] = []
    public private(set) var open: [LoomNavShape] = []
    public private(set) var ignoredShapes = 0
    public private(set) var version = 0
    public private(set) var lastUpdatedCells = 0
    public private(set) var lastExpanded = 0
    public private(set) var work = 0

    public private(set) var clearance: [Float]
    private let bucketColumns: Int
    private let bucketRows: Int
    private var bucketFirst: [Int32]
    private var bucketBlockedEnd: [Int32]
    private var bucketItems: [Int32] = []
    private var bucketRanges: [LoomNavCellRect] = []
    private var bucketCursor: [Int32] = []
    private var shapeStamps: [UInt32] = []
    private var shapeGeneration: UInt32 = 0
    private var candidates: [Int32] = []

    private struct Visit {
        var cost: Float = 0
        var parent: Int32 = -1
        var opened: UInt32 = 0
        var closed: UInt32 = 0
    }

    private struct ComponentEntry {
        var radiusBits: UInt32; var radius: Float; var lastUse: Int
        var labels: [Int32]; var edges: [UInt8]; var passMask: [UInt64]; var safeMask: [UInt64]
        var sizes: [Int32]; var offsets: [Int]; var cells: [Int32]
    }
    private struct RadixQueue {
        struct Entry { var prio: UInt64 = 0; var node: Int32 = 0; var next: Int32 = -1 }
        var head = [Int32](repeating: -1, count: 65); var entries: [Entry] = []
        var zeroHeap: [(prio: UInt64, node: Int32)] = []
        var entryCount = 0; var mask: UInt64 = 0; var hasZero = false; var last: UInt64 = 0; var count = 0
        @inline(__always) mutating func reset() { for i in 0..<65 { head[i] = -1 }; zeroHeap.removeAll(keepingCapacity: true); entryCount = 0; mask = 0; hasZero = false; last = 0; count = 0 }
        mutating func reserve(_ n: Int) { if entries.count < n { entries = [Entry](repeating: Entry(), count: n) } }
        @inline(__always) mutating func zeroPush(prio: UInt64, node: Int32) {
            var i = zeroHeap.count
            zeroHeap.append((prio, node))
            while i > 0 {
                let p = (i &- 1) >> 1
                let parent = zeroHeap[p]
                if prio < parent.prio || (prio == parent.prio && node < parent.node) {
                    zeroHeap[i] = parent
                    i = p
                } else {
                    break
                }
            }
            zeroHeap[i] = (prio, node)
            hasZero = true
        }
        @inline(__always) mutating func zeroPop() -> (prio: UInt64, node: Int32) {
            let best = zeroHeap[0]
            let tail = zeroHeap.removeLast()
            let n = zeroHeap.count
            if n > 0 {
                var i = 0
                while true {
                    let l = (i &<< 1) &+ 1
                    if l >= n { break }
                    var c = l
                    var cv = zeroHeap[l]
                    let r = l &+ 1
                    if r < n {
                        let rv = zeroHeap[r]
                        if rv.prio < cv.prio || (rv.prio == cv.prio && rv.node < cv.node) {
                            c = r
                            cv = rv
                        }
                    }
                    if cv.prio < tail.prio || (cv.prio == tail.prio && cv.node < tail.node) {
                        zeroHeap[i] = cv
                        i = c
                    } else {
                        break
                    }
                }
                zeroHeap[i] = tail
            }
            hasZero = n > 0
            return best
        }
        @inline(__always) mutating func push(node nd: Int32, score: Float, cost: Float) {
            let p = UInt64(score.bitPattern) << 32 | UInt64(~cost.bitPattern)
            if p <= last { zeroPush(prio: p, node: nd); count &+= 1; return }
            let b = 64 &- (p ^ last).leadingZeroBitCount
            if entryCount == entries.count { entries.append(Entry()) }
            entries[entryCount] = Entry(prio: p, node: nd, next: head[b]); head[b] = Int32(entryCount); entryCount &+= 1
            mask |= 1 &<< (b &- 1); count &+= 1
        }
        @inline(__always) mutating func pop() -> (node: Int32, cost: Float) {
            count &-= 1
            if !hasZero {
                let b = mask.trailingZeroBitCount &+ 1, cur = head[b]; head[b] = -1; mask &= ~(1 &<< (b &- 1))
                var bestId = cur, bestE = entries[Int(cur)], it = bestE.next
                while it >= 0 { let e = entries[Int(it)]; if e.prio < bestE.prio || (e.prio == bestE.prio && e.node < bestE.node) { bestE = e; bestId = it }; it = e.next }
                last = bestE.prio; it = cur
                while it >= 0 {
                    let entry = entries[Int(it)]
                    let nxt = entry.next
                    if it != bestId {
                        let p = entry.prio
                        if p <= last { zeroPush(prio: p, node: entry.node) }
                        else {
                            let nb = 64 &- (p ^ last).leadingZeroBitCount
                            entries[Int(it)].next = head[nb]; head[nb] = it; mask |= 1 &<< (nb &- 1)
                        }
                    }
                    it = nxt
                }
                return (bestE.node, Float(bitPattern: ~UInt32(truncatingIfNeeded: bestE.prio)))
            }
            let best = zeroPop()
            return (best.node, Float(bitPattern: ~UInt32(truncatingIfNeeded: best.prio)))
        }
    }
    private var visits: [Visit] = []; private var searchGeneration: UInt32 = 0; private var heap = LoomPathHeap(); private var radixQueue = RadixQueue()
    private var componentCache: [ComponentEntry] = []; private var componentCacheVersion = -1; private var componentClock = 0; private var lastComponentSlot = -1
    private var lastPathVersion = -1; private var lastPathRadiusBits: UInt32 = 0; private var pathQueryScratch: [Int32] = []

    public var cellCount: Int { columns * rows }

    public init?(originX: Float, originZ: Float, sizeX: Float, sizeZ: Float, cell: Float, maxCells: Int = 1 << 20, shapeCellBudget: Int? = nil) {
        guard LoomNavShape.valid(originX, originZ), cell.isFinite, cell >= 0.01, cell <= 100,
              sizeX.isFinite, sizeZ.isFinite, sizeX > 0, sizeZ > 0, sizeX <= LoomNavShape.sizeLimit, sizeZ <= LoomNavShape.sizeLimit, maxCells > 0 else { return nil }
        let columns = max(1, Int((sizeX / cell - 0.5).rounded(.up)))
        let rows = max(1, Int((sizeZ / cell - 0.5).rounded(.up)))
        guard columns <= maxCells, rows <= maxCells, columns * rows <= maxCells else { return nil }
        self.originX = originX
        self.originZ = originZ
        self.sizeX = sizeX
        self.sizeZ = sizeZ
        self.cell = cell
        let halfCell = cell * 0.5
        sampleWidthX = sizeX < halfCell ? sizeX : cell
        sampleWidthZ = sizeZ < halfCell ? sizeZ : cell
        self.columns = columns; self.rows = rows
        if columns > 0 && (columns & (columns - 1)) == 0 { columnShift = columns.trailingZeroBitCount; columnMask = columns - 1 }
        else { columnShift = -1; columnMask = 0 }
        exactInvCell = cell.significand == 1.0 ? 1.0 / cell : 0
        maxRadius = cell * Self.radiusCells
        cap = maxRadius + cell
        self.shapeCellBudget = max(0, shapeCellBudget ?? min(maxCells, .max / 16) * 16)
        clearance = [Float](repeating: maxRadius + cell, count: columns * rows)
        bucketColumns = (columns + Self.bucketSpan - 1) / Self.bucketSpan
        bucketRows = (rows + Self.bucketSpan - 1) / Self.bucketSpan
        bucketFirst = [Int32](repeating: 0, count: bucketColumns * bucketRows + 1)
        bucketBlockedEnd = [Int32](repeating: 0, count: bucketColumns * bucketRows)
    }

    @inline(__always)
    func centerX(_ i: Int) -> Float { originX + (Float(i) + 0.5) * sampleWidthX }

    @inline(__always)
    func centerZ(_ j: Int) -> Float { originZ + (Float(j) + 0.5) * sampleWidthZ }

    @inline(__always)
    func center(_ c: Int) -> SIMD2<Float> {
        let j = c / columns
        return SIMD2(centerX(c - j * columns), centerZ(j))
    }

    @inline(__always) static func clampFloor(_ v: Float, max maxIdx: Int) -> Int {
        if !(v > 0) { return 0 }; return v >= Float(maxIdx) ? maxIdx : Int(v)
    }
    @inline(__always) static func clampCeil(_ v: Float, max maxIdx: Int) -> Int {
        if !(v > 0) { return 0 }; if v >= Float(maxIdx) { return maxIdx }
        let t = Int(v); return Float(t) < v ? t + 1 : t
    }
    @inline(__always) func column(_ x: Float) -> Int {
        Self.clampFloor(exactInvCell > 0 ? (x - originX) * exactInvCell : (x - originX) / cell, max: columns - 1)
    }
    @inline(__always) func row(_ z: Float) -> Int {
        Self.clampFloor(exactInvCell > 0 ? (z - originZ) * exactInvCell : (z - originZ) / cell, max: rows - 1)
    }

    func cellIndex(_ p: SIMD2<Float>) -> Int { row(p.y) * columns + column(p.x) }

    public func clamp(_ p: SIMD2<Float>) -> SIMD2<Float> {
        SIMD2(min(max(p.x, originX), originX + sizeX), min(max(p.y, originZ), originZ + sizeZ))
    }

    func cells(minX: Float, maxX: Float, minZ: Float, maxZ: Float) -> LoomNavCellRect {
        func bounds(_ low: Float, _ high: Float, _ origin: Float, _ sampleWidth: Float, _ count: Int) -> (Int, Int) {
            if sampleWidth < cell {
                let center = origin + 0.5 * sampleWidth
                return low <= center && center <= high ? (0, 0) : (1, -1)
            }
            let inv = exactInvCell
            let loV = (inv > 0 ? (low - origin) * inv : (low - origin) / cell) - 0.5
            let hiV = (inv > 0 ? (high - origin) * inv : (high - origin) / cell) - 0.5
            return (Self.clampCeil(loV, max: count), hiV >= 0 ? Self.clampFloor(hiV, max: count - 1) : -1)
        }
        let (i0, i1) = bounds(minX, maxX, originX, sampleWidthX, columns)
        let (j0, j1) = bounds(minZ, maxZ, originZ, sampleWidthZ, rows)
        return LoomNavCellRect(i0: i0, j0: j0, i1: i1, j1: j1)
    }

    func cells(_ s: LoomNavShape, pad: Float) -> LoomNavCellRect {
        cells(minX: s.x - s.extentX - pad, maxX: s.x + s.extentX + pad, minZ: s.z - s.extentZ - pad, maxZ: s.z + s.extentZ + pad)
    }

    public func clearance(at p: SIMD2<Float>) -> Float {
        evaluate(clamp(p))
    }

    @discardableResult
    public func update(blocked newBlocked: [LoomNavShape], open newOpen: [LoomNavShape]) -> Int {
        var budget = shapeCellBudget
        var ignored = 0
        func accept(_ shapes: [LoomNavShape], pad: Float) -> [LoomNavShape] {
            var out: [LoomNavShape] = []
            out.reserveCapacity(shapes.count)
            for s in shapes {
                let area = cells(s, pad: pad).count
                if area > budget {
                    ignored += 1
                    continue
                }
                budget -= area
                out.append(s)
            }
            return out
        }
        let nextBlocked = accept(newBlocked, pad: cap)
        let nextOpen = accept(newOpen, pad: 0)
        ignoredShapes = ignored
        lastUpdatedCells = 0
        if version > 0 && nextBlocked == blocked && nextOpen == open { return 0 }
        var dirty: [LoomNavCellRect] = [], full = version == 0, addedOnly: [LoomNavShape] = [], pureAdd = false
        if !full {
            let (remB, addB) = Self.diffSplit(blocked, nextBlocked), (remO, addO) = Self.diffSplit(open, nextOpen)
            if remB.count + addB.count + remO.count + addO.count > 32 { full = true }
            else {
                for s in remB { let r = cells(s, pad: cap); if !r.isEmpty { dirty.append(r) } }
                for s in addB { let r = cells(s, pad: cap); if !r.isEmpty { dirty.append(r) } }
                for s in remO { let r = cells(s, pad: 0); if !r.isEmpty { dirty.append(r) } }
                for s in addO { let r = cells(s, pad: 0); if !r.isEmpty { dirty.append(r) } }
                var areaSum = 0; for r in dirty { areaSum += r.count }
                if areaSum > cellCount / 2 { full = true }
                else {
                    if remB.isEmpty && remO.isEmpty && addO.isEmpty && !addB.isEmpty { pureAdd = true; addedOnly = addB }
                    Self.mergeDirtyRects(&dirty)
                }
            }
        }
        blocked = nextBlocked; open = nextOpen; rebuildBuckets()
        var updated = 0
        if full { recomputeFull(clearFirst: version != 0); updated = cellCount }
        else if pureAdd {
            var grid: [Float] = []; swap(&grid, &clearance); defer { swap(&grid, &clearance) }
            let fullRect = LoomNavCellRect(i0: 0, j0: 0, i1: columns - 1, j1: rows - 1)
            for s in addedOnly { applyBlocked(s, in: fullRect, grid: &grid) }
            if !open.isEmpty {
                let bc = blocked.count
                for rect in dirty {
                    beginCandidates()
                    collectCandidates(in: rect)
                    for item in candidates {
                        let k = Int(item)
                        if k >= bc { applyOpen(open[k - bc], in: rect, grid: &grid) }
                    }
                }
            }
            for rect in dirty { updated += rect.count }
        } else {
            for rect in dirty { recompute(rect); updated += rect.count }
        }
        version += 1; lastUpdatedCells = updated
        return updated
    }

    private static func mergeDirtyRects(_ rects: inout [LoomNavCellRect]) {
        guard rects.count > 1 else { return }
        if rects.count > 2 {
            rects.sort { ($0.j0, $0.i0, $0.j1, $0.i1) < ($1.j0, $1.i0, $1.j1, $1.i1) }
        }
        var count = 0
        for read in rects.indices {
            var next = rects[read]
            var i = 0
            while i < count {
                let prior = rects[i]
                if next.i0 <= prior.i1 && prior.i0 <= next.i1 && next.j0 <= prior.j1 && prior.j0 <= next.j1 {
                    let joined = LoomNavCellRect(i0: min(next.i0, prior.i0), j0: min(next.j0, prior.j0),
                                                 i1: max(next.i1, prior.i1), j1: max(next.j1, prior.j1))
                    let overlap = next.intersection(prior)
                    if joined.count == next.count + prior.count - overlap.count {
                        next = joined
                        count -= 1
                        rects[i] = rects[count]
                        i = 0
                        continue
                    }
                }
                i += 1
            }
            rects[count] = next
            count += 1
        }
        rects.removeLast(rects.count - count)
    }

    static func diffSplit(_ old: [LoomNavShape], _ new: [LoomNavShape]) -> ([LoomNavShape], [LoomNavShape]) {
        let common = min(old.count, new.count)
        var rem: [LoomNavShape] = [], add: [LoomNavShape] = []
        for i in 0..<common where old[i] != new[i] { rem.append(old[i]); add.append(new[i]) }
        if old.count > common { rem.append(contentsOf: old[common...]) }
        if new.count > common { add.append(contentsOf: new[common...]) }
        if rem.isEmpty || add.isEmpty {
            var seen: Set<LoomNavShape> = []
            if rem.isEmpty { return ([], add.filter { seen.insert($0).inserted }) }
            return (rem.filter { seen.insert($0).inserted }, [])
        }
        var counts: [LoomNavShape: Int] = [:]
        for s in rem { counts[s, default: 0] += 1 }
        for s in add { counts[s, default: 0] -= 1 }
        var ro: [LoomNavShape] = [], ao: [LoomNavShape] = []
        for (k, v) in counts { if v > 0 { ro.append(k) } else if v < 0 { ao.append(k) } }
        return (ro, ao)
    }

    private func rebuildBuckets() {
        let bCols = bucketColumns, bucketCount = bCols * bucketRows, bc = blocked.count, total = bc + open.count
        var first: [Int32] = [], bEnd: [Int32] = [], items: [Int32] = [], ranges: [LoomNavCellRect] = [], cursor: [Int32] = []
        swap(&first, &bucketFirst); swap(&bEnd, &bucketBlockedEnd); swap(&items, &bucketItems); swap(&ranges, &bucketRanges); swap(&cursor, &bucketCursor)
        defer { swap(&first, &bucketFirst); swap(&bEnd, &bucketBlockedEnd); swap(&items, &bucketItems); swap(&ranges, &bucketRanges); swap(&cursor, &bucketCursor) }
        ranges.removeAll(keepingCapacity: true); if ranges.capacity < total { ranges.reserveCapacity(total) }
        for i in 0...bucketCount { first[i] = 0 }; for i in 0..<bucketCount { bEnd[i] = 0 }
        let padB = cap + cell, padO = cell
        for k in 0..<total {
            let isB = k < bc
            let r = cells(isB ? blocked[k] : open[k - bc], pad: isB ? padB : padO)
            let rg = r.isEmpty ? r : LoomNavCellRect(i0: r.i0 >> 3, j0: r.j0 >> 3, i1: r.i1 >> 3, j1: r.j1 >> 3)
            ranges.append(rg); guard !rg.isEmpty else { continue }
            for bj in rg.j0...rg.j1 { let rb = bj * bCols; for bi in rg.i0...rg.i1 { let b = rb + bi; first[b + 1] += 1; if isB { bEnd[b] += 1 } } }
        }
        for b in 0..<bucketCount { let st = first[b]; bEnd[b] += st; first[b + 1] += st }
        if cursor.count != bucketCount { cursor = [Int32](repeating: 0, count: bucketCount) }
        for b in 0..<bucketCount { cursor[b] = first[b] }
        let needed = Int(first[bucketCount]); if items.count < needed { items = [Int32](repeating: 0, count: needed) }
        for k in 0..<total {
            let rg = ranges[k]; guard !rg.isEmpty else { continue }; let ik = Int32(k)
            for bj in rg.j0...rg.j1 { let rb = bj * bCols; for bi in rg.i0...rg.i1 { let b = rb + bi, pos = Int(cursor[b]); items[pos] = ik; cursor[b] = Int32(pos + 1) } }
        }
        if shapeStamps.count < total { shapeStamps = [UInt32](repeating: 0, count: total); shapeGeneration = 0 }
    }

    private func beginCandidates() {
        if shapeGeneration == UInt32.max {
            for i in shapeStamps.indices { shapeStamps[i] = 0 }
            shapeGeneration = 0
        }
        shapeGeneration += 1
        candidates.removeAll(keepingCapacity: true)
    }

    private func collectCandidates(in rect: LoomNavCellRect) {
        let span = Self.bucketSpan
        for bj in (rect.j0 / span)...(rect.j1 / span) {
            for bi in (rect.i0 / span)...(rect.i1 / span) {
                let b = bj * bucketColumns + bi
                for k in Int(bucketFirst[b])..<Int(bucketFirst[b + 1]) {
                    let item = bucketItems[k]
                    if shapeStamps[Int(item)] != shapeGeneration {
                        shapeStamps[Int(item)] = shapeGeneration
                        candidates.append(item)
                    }
                }
            }
        }
    }

    private func applyBlocked(_ s: LoomNavShape, in rect: LoomNavCellRect, grid: inout [Float]) {
        let r = cells(s, pad: cap).intersection(rect); guard !r.isEmpty else { return }
        work += r.count
        let ox = originX, oz = originZ, swx = sampleWidthX, swz = sampleWidthZ, cols = columns
        let sx = s.x, sz = s.z, hw = s.halfWidth, hd = s.halfDepth
        let farCoord = max(abs(ox), abs(oz), abs(ox + sizeX), abs(oz + sizeZ), abs(sx), abs(sz), hw, hd)
        let padEps = max(cell * 0.01, farCoord.ulp * 8)
        let invExact = exactInvCell > 0 && swx == cell
        let invSwx = invExact ? exactInvCell : 1 / swx
        let idxPad = invExact ? 0 : 1
        if s.kind == .circle {
            let maxR = hw + cap + padEps, maxR2 = maxR * maxR
            for j in r.j0...r.j1 {
                let dz = (oz + (Float(j) + 0.5) * swz) - sz, dz2 = dz * dz; if dz2 > maxR2 { continue }
                let sp = (maxR2 - dz2).squareRoot()
                let i0 = max(r.i0, Self.clampCeil((sx - sp - ox) * invSwx - 0.5, max: cols) - idxPad), i1 = min(r.i1, Self.clampFloor((sx + sp - ox) * invSwx - 0.5, max: cols - 1) + idxPad)
                if i0 > i1 { continue }; let base = j * cols
                for i in i0...i1 {
                    let idx = base + i, cur = grid[idx]; if cur + hw < 0 { continue }
                    let dx = (ox + (Float(i) + 0.5) * swx) - sx, d2 = dx * dx + dz2, lim = (cur + hw) * 1.0002 + 1e-4
                    if d2 <= lim * lim { let d = d2.squareRoot() - hw; if d < cur { grid[idx] = d } }
                }
            }
            return
        }
        let cs = s.cosine, sn = s.sine, exW = hw + cap + padEps, exD = hd + cap + padEps
        let narrowX = abs(cs) >= 1e-3 && abs(sn) >= 1e-3
        let invC = narrowX ? 1 / cs : 0, invS = narrowX ? 1 / sn : 0
        for j in r.j0...r.j1 {
            let dz = (oz + (Float(j) + 0.5) * swz) - sz; var i0 = r.i0, i1 = r.i1
            if sn == 0 {
                if abs(dz) > exD { continue }
            } else if cs == 0 {
                if abs(dz) > exW { continue }
            } else if narrowX {
                let r1 = dz * sn, l1 = (r1 - exW) * invC, h1 = (r1 + exW) * invC, r2 = -dz * cs, l2 = (r2 - exD) * invS, h2 = (r2 + exD) * invS
                let xLo = max(cs > 0 ? l1 : h1, sn > 0 ? l2 : h2) - padEps, xHi = min(cs > 0 ? h1 : l1, sn > 0 ? h2 : l2) + padEps
                if xLo > xHi { continue }
                i0 = max(i0, Self.clampCeil((sx + xLo - ox) * invSwx - 0.5, max: cols) - idxPad); i1 = min(i1, Self.clampFloor((sx + xHi - ox) * invSwx - 0.5, max: cols - 1) + idxPad)
                if i0 > i1 { continue }
            } else {
                if abs(dz) > s.extentZ + cap + padEps { continue }
            }
            let dzS = dz * sn, dzC = dz * cs, base = j * cols
            for i in i0...i1 {
                let idx = base + i, cur = grid[idx], dx = (ox + (Float(i) + 0.5) * swx) - sx
                let lx = abs(dx * cs - dzS) - hw; if lx > cur { continue }
                let lz = abs(dx * sn + dzC) - hd; if lz > cur { continue }
                let d = (lx <= 0 && lz <= 0) ? max(lx, lz) : (max(lx, 0) * max(lx, 0) + max(lz, 0) * max(lz, 0)).squareRoot()
                if d < cur { grid[idx] = d }
            }
        }
    }
    private func applyOpen(_ s: LoomNavShape, in rect: LoomNavCellRect, grid: inout [Float]) {
        let r = cells(s, pad: 0).intersection(rect); guard !r.isEmpty else { return }
        work += r.count
        let ox = originX, oz = originZ, swx = sampleWidthX, swz = sampleWidthZ, cols = columns
        let sx = s.x, sz = s.z, hw = s.halfWidth, hd = s.halfDepth
        if s.kind == .circle {
            let hw2 = hw * hw * 1.0002 + 1e-4
            for j in r.j0...r.j1 {
                let dz = (oz + (Float(j) + 0.5) * swz) - sz, dz2 = dz * dz; if dz2 > hw2 { continue }; let base = j * cols
                for i in r.i0...r.i1 { let dx = (ox + (Float(i) + 0.5) * swx) - sx, d2 = dx * dx + dz2; if d2 > hw2 { continue }; let depth = -(d2.squareRoot() - hw); if depth >= 0 && depth > grid[base + i] { grid[base + i] = depth } }
            }
            return
        }
        let cs = s.cosine, sn = s.sine
        for j in r.j0...r.j1 {
            let dz = (oz + (Float(j) + 0.5) * swz) - sz, dzS = dz * sn, dzC = dz * cs, base = j * cols
            for i in r.i0...r.i1 {
                let dx = (ox + (Float(i) + 0.5) * swx) - sx
                let lx = abs(dx * cs - dzS) - hw; if lx > 0 { continue }
                let lz = abs(dx * sn + dzC) - hd; if lz > 0 { continue }
                let depth = -max(lx, lz); if depth >= 0 && depth > grid[base + i] { grid[base + i] = depth }
            }
        }
    }
    private func recomputeFull(clearFirst: Bool) {
        let fullRect = LoomNavCellRect(i0: 0, j0: 0, i1: columns - 1, j1: rows - 1)
        var grid: [Float] = []; swap(&grid, &clearance); defer { swap(&grid, &clearance) }
        if clearFirst { let count = cellCount, cVal = cap; for idx in 0..<count { grid[idx] = cVal } }
        for s in blocked { applyBlocked(s, in: fullRect, grid: &grid) }
        for s in open { applyOpen(s, in: fullRect, grid: &grid) }
    }
    private func recompute(_ rect: LoomNavCellRect) {
        var grid: [Float] = []; swap(&grid, &clearance); defer { swap(&grid, &clearance) }
        let cVal = cap, cols = columns
        for j in rect.j0...rect.j1 { let base = j * cols; for i in rect.i0...rect.i1 { grid[base + i] = cVal } }
        beginCandidates(); collectCandidates(in: rect); let bc = blocked.count
        for item in candidates { let k = Int(item); if k < bc { applyBlocked(blocked[k], in: rect, grid: &grid) } }
        if !open.isEmpty { for item in candidates { let k = Int(item); if k >= bc { applyOpen(open[k - bc], in: rect, grid: &grid) } } }
    }

    @inline(__always) private func bucket(_ i: Int, _ j: Int) -> Int { (j >> 3) * bucketColumns + (i >> 3) }
    func evaluate(_ p: SIMD2<Float>) -> Float {
        work += 1
        let px = p.x, pz = p.y, b = bucket(column(px), row(pz))
        let start = Int(bucketFirst[b]), blockedEnd = Int(bucketBlockedEnd[b]), end = Int(bucketFirst[b + 1])
        var value = cap; if start == end { return value }
        for k in start..<blockedEnd {
            let s = blocked[Int(bucketItems[k])], dx = px - s.x, dz = pz - s.z, gap = value > 0 ? value : 0
            if s.kind == .circle {
                if abs(dx) > s.extentX + gap + 1e-4 || abs(dz) > s.extentZ + gap + 1e-4 || value + s.halfWidth < 0 { continue }
                let d2 = dx * dx + dz * dz, lim = (value + s.halfWidth) * 1.0002 + 1e-4; if d2 > lim * lim { continue }
                let d = d2.squareRoot() - s.halfWidth; if d < value { value = d }
            } else {
                let bg = gap * 1.415 + 1e-4; if abs(dx) > s.extentX + bg || abs(dz) > s.extentZ + bg { continue }
                let lx = abs(dx * s.cosine - dz * s.sine) - s.halfWidth; if lx > value { continue }
                let lz = abs(dx * s.sine + dz * s.cosine) - s.halfDepth; if lz > value { continue }
                let d = (lx <= 0 && lz <= 0) ? max(lx, lz) : (max(lx, 0) * max(lx, 0) + max(lz, 0) * max(lz, 0)).squareRoot()
                if d < value { value = d }
            }
        }
        if blockedEnd < end {
            let bc = blocked.count
            for k in blockedEnd..<end {
                let s = open[Int(bucketItems[k]) - bc], dx = px - s.x, dz = pz - s.z
                if abs(dx) > s.extentX || abs(dz) > s.extentZ { continue }
                let depth = -s.distance(x: px, z: pz)
                if depth >= 0 && depth > value { value = depth }
            }
        }
        return value
    }

    func segmentClear(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ r: Float, _ fa: Float, _ fb: Float, limit: Int = .max) -> Bool {
        if fa < r || fb < r { return false }
        if a == b || blocked.isEmpty { return true }
        let forward = a.x != b.x ? a.x < b.x : a.y < b.y
        let (first, last) = forward ? (a, b) : (b, a)
        let start = SIMD2<Double>(first), delta = SIMD2<Double>(last) - start
        let margin = Double(min(fa, fb)) - Double(r)
        if 4 * margin * margin >= (delta * delta).sum() { return true }
        let span = Double(cell) * Double(Self.bucketSpan)
        let count = max(1, Int((max(abs(delta.x), abs(delta.y)) / span).rounded(.up)))
        guard count <= limit - work else { return false }
        work += count
        let blocked = self.blocked, open = self.open
        let middle = start + delta * 0.5, reach = SIMD2(abs(delta.x), abs(delta.y)) * 0.5 + Double(r)
        var obstacles: [Range<Double>] = [], openings: [Range<Double>] = []
        func crosses(_ item: Int32) -> Bool {
            let k = Int(item)
            let opening = k >= blocked.count
            let shape = opening ? open[k - blocked.count] : blocked[k]
            let gap = SIMD2(abs(Double(shape.x) - middle.x), abs(Double(shape.z) - middle.y)) - reach
            if gap.x > Double(shape.extentX) * 1.001 || gap.y > Double(shape.extentZ) * 1.001 { return true }
            guard let interval = shape.interval(from: start, delta: delta, radius: Double(r), opening: opening) else { return true }
            if opening {
                openings.append(interval)
            } else {
                if open.isEmpty { return false }
                obstacles.append(interval)
            }
            return true
        }
        var i = column(first.x), j = row(first.y)
        let b = bucket(i, j)
        if count == 1, b == bucket(column(last.x), row(last.y)) {
            for k in bucketFirst[b]..<bucketFirst[b + 1] where !crosses(bucketItems[Int(k)]) { return false }
        } else if open.isEmpty {
            beginCandidates()
            for step in 1...count {
                let p = step == count ? last : SIMD2<Float>(start + delta * (Double(step) / Double(count)))
                let ni = column(p.x), nj = row(p.y)
                for bj in (min(j, nj) >> 3)...(max(j, nj) >> 3) {
                    let rb = bj * bucketColumns
                    for bi in (min(i, ni) >> 3)...(max(i, ni) >> 3) {
                        for k in Int(bucketFirst[rb + bi])..<Int(bucketFirst[rb + bi + 1]) {
                            let item = bucketItems[k]
                            if shapeStamps[Int(item)] != shapeGeneration { shapeStamps[Int(item)] = shapeGeneration; if !crosses(item) { return false } }
                        }
                    }
                }
                i = ni; j = nj
            }
            return true
        } else {
            beginCandidates()
            for step in 1...count {
                let p = step == count ? last : SIMD2<Float>(start + delta * (Double(step) / Double(count)))
                let ni = column(p.x), nj = row(p.y)
                collectCandidates(in: LoomNavCellRect(i0: min(i, ni), j0: min(j, nj), i1: max(i, ni), j1: max(j, nj)))
                i = ni
                j = nj
            }
            for item in candidates where !crosses(item) { return false }
        }
        if obstacles.isEmpty { return true }
        obstacles.sort { $0.lowerBound < $1.lowerBound }
        openings.sort { $0.lowerBound < $1.lowerBound }
        var covered = 0.0, next = 0
        for interval in obstacles {
            covered = max(covered, interval.lowerBound)
            while covered < interval.upperBound {
                guard next < openings.count, openings[next].lowerBound <= covered else { return false }
                covered = max(covered, openings[next].upperBound)
                next += 1
            }
        }
        return true
    }

    @inline(__always)
    func edgeClear(_ c: Int, _ n: Int, _ r: Float) -> Bool {
        segmentClear(center(c), center(n), r, clearance[c], clearance[n])
    }

    func radius(_ r: Float) -> Float {
        r.isFinite ? min(max(r, 0), maxRadius) : 0
    }

    func nearestWalkable(_ p: SIMD2<Float>, _ r: Float, ci: Int? = nil, cj: Int? = nil) -> Int? {
        let ci = ci ?? column(p.x), cj = cj ?? row(p.y), cols = columns, rows = self.rows
        if clearance[cj * cols + ci] >= r { return cj * cols + ci }
        let ox = originX, oz = originZ, swx = sampleWidthX, swz = sampleWidthZ, px = p.x, py = p.y, cell = self.cell
        var best = -1, bestDistance = Float.infinity, checks = 0
        var grid: [Float] = []; swap(&grid, &clearance); defer { swap(&grid, &clearance); work += checks }
        let rings = max(ci, cols - 1 - ci, cj, rows - 1 - cj); var ring = 1
        while ring <= rings {
            if best >= 0, (Float(ring) - 0.5) * cell > bestDistance.squareRoot() { break }
            let j0 = cj - ring, j1 = cj + ring, i0 = ci - ring, i1 = ci + ring, loI = max(i0, 0), hiI = min(i1, cols - 1)
            if j0 >= 0 {
                let base = j0 * cols, qz = (oz + (Float(j0) + 0.5) * swz) - py, qz2 = qz * qz
                for i in loI...hiI { checks += 1; let c = base + i; if grid[c] >= r { let qx = (ox + (Float(i) + 0.5) * swx) - px, d = qx * qx + qz2; if d < bestDistance || (d == bestDistance && c < best) { best = c; bestDistance = d } } }
            }
            if i0 >= 0 || i1 < cols {
                let qx0 = i0 >= 0 ? (ox + (Float(i0) + 0.5) * swx) - px : 0, qx1 = i1 < cols ? (ox + (Float(i1) + 0.5) * swx) - px : 0
                for j in max(0, j0 + 1)..<min(rows, j1) {
                    let base = j * cols, qz = (oz + (Float(j) + 0.5) * swz) - py, qz2 = qz * qz
                    if i0 >= 0 { checks += 1; let c = base + i0; if grid[c] >= r { let d = qx0 * qx0 + qz2; if d < bestDistance || (d == bestDistance && c < best) { best = c; bestDistance = d } } }
                    if i1 < cols { checks += 1; let c = base + i1; if grid[c] >= r { let d = qx1 * qx1 + qz2; if d < bestDistance || (d == bestDistance && c < best) { best = c; bestDistance = d } } }
                }
            }
            if j1 < rows {
                let base = j1 * cols, qz = (oz + (Float(j1) + 0.5) * swz) - py, qz2 = qz * qz
                for i in loI...hiI { checks += 1; let c = base + i; if grid[c] >= r { let qx = (ox + (Float(i) + 0.5) * swx) - px, d = qx * qx + qz2; if d < bestDistance || (d == bestDistance && c < best) { best = c; bestDistance = d } } }
            }
            ring += 1
        }
        return best >= 0 ? best : nil
    }

    private func startCell(_ p: SIMD2<Float>, _ r: Float, _ fp: Float) -> Int? {
        if fp < r { return nearestWalkable(p, r) }
        let ci = column(p.x), cj = row(p.y)
        let j0 = max(cj - 1, 0), j1 = min(cj + 1, rows - 1), i0 = max(ci - 1, 0), i1 = min(ci + 1, columns - 1)
        var pickedMask = 0
        while true {
            var bestC = -1, bestBit = 0, bit = 1, bestD = Float.infinity
            for j in j0...j1 {
                let base = j * columns, z = centerZ(j)
                for i in i0...i1 {
                    if pickedMask & bit == 0 {
                        let c = base + i
                        if clearance[c] >= r { let qx = centerX(i) - p.x, qz = z - p.y, d = qx * qx + qz * qz; if d < bestD || (d == bestD && c < bestC) { bestD = d; bestC = c; bestBit = bit } }
                    }
                    bit <<= 1
                }
            }
            if bestC < 0 { return nil }; pickedMask |= bestBit
            let fc = clearance[bestC], m = Double(min(fp, fc)) - Double(r)
            let cBest = center(bestC), bdx = Double(cBest.x) - Double(p.x), bdz = Double(cBest.y) - Double(p.y)
            if 4 * m * m >= bdx * bdx + bdz * bdz || segmentClear(p, cBest, r, fp, fc) { return bestC }
        }
    }
    private func hasMatchingVisibleExit(_ p: SIMD2<Float>, _ r: Float, _ fp: Float, slot: Int, targetLabel: Int32) -> Bool {
        let ci = column(p.x), cj = row(p.y)
        for j in max(cj - 1, 0)...min(cj + 1, rows - 1) {
            let base = j * columns, z = centerZ(j)
            for i in max(ci - 1, 0)...min(ci + 1, columns - 1) {
                let c = base + i
                if componentCache[slot].labels[c] == targetLabel {
                    let fc = clearance[c], qx = Double(centerX(i)) - Double(p.x), qz = Double(z) - Double(p.y), m = Double(min(fp, fc)) - Double(r)
                    if 4 * m * m >= qx * qx + qz * qz || segmentClear(p, SIMD2(centerX(i), z), r, fp, fc) { return true }
                }
            }
        }
        return false
    }

    private func visibleCells(_ p: SIMD2<Float>, _ r: Float, _ fp: Float) -> [Int] {
        guard fp >= r else { return [] }
        let ci = column(p.x), cj = row(p.y)
        var found: [(Float, Int)] = []
        for j in max(cj - 1, 0)...min(cj + 1, rows - 1) {
            for i in max(ci - 1, 0)...min(ci + 1, columns - 1) {
                let c = j * columns + i
                guard clearance[c] >= r else { continue }
                let q = center(c) - p
                found.append((q.x * q.x + q.y * q.y, c))
            }
        }
        found.sort { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
        return found.compactMap { segmentClear(p, center($0.1), r, fp, clearance[$0.1]) ? $0.1 : nil }
    }

    private func nextSearchGeneration() -> UInt32 {
        if visits.count != cellCount || searchGeneration == .max {
            visits = [Visit](repeating: Visit(), count: cellCount)
            searchGeneration = 0
        }
        searchGeneration += 1
        return searchGeneration
    }

    private struct Steps {
        let straight: Float
        let diagonal: Float

        init(_ grid: LoomNavGrid, radius: Float) {
            let far = max(abs(grid.originX), abs(grid.originZ), abs(grid.originX + grid.sizeX), abs(grid.originZ + grid.sizeZ))
            straight = radius + grid.cell * 0.501 + far.ulp * 2
            diagonal = radius + grid.cell * LoomNavGrid.diagonalStep * 0.501 + far.ulp * 2
        }

        @inline(__always)
        func areOpen(_ from: Float, _ to: Float, direction: Int) -> Bool {
            min(from, to) >= (direction < 4 ? straight : diagonal)
        }
    }

    @inline(__always) private static func octileH(_ ni: Int, _ nj: Int, _ ai: Int, _ aj: Int, _ cell: Float, _ de: Float, _ slack: Float) -> Float {
        let dx = abs(ni &- ai), dz = abs(nj &- aj)
        return max(0, cell * (Float(max(dx, dz)) + de * Float(min(dx, dz))) - slack)
    }
    private func searchWithEdges(from start: Int, goals: [Int], singleGoal: Int, trackBest: Bool, aim: Int, slack: Float, target: SIMD2<Float>, slot: Int, maxExpanded: Int) -> (end: Int, reached: Bool) {
        let stamp = nextSearchGeneration()
        var visits: [Visit] = [], rq = RadixQueue(), edges: [UInt8] = []
        swap(&visits, &self.visits); swap(&rq, &self.radixQueue); swap(&edges, &componentCache[slot].edges)
        defer { swap(&visits, &self.visits); swap(&rq, &self.radixQueue); swap(&edges, &componentCache[slot].edges) }
        rq.reset(); rq.reserve(min(cellCount * 2, 1 << 16))
        let cols = columns, colShift = columnShift, colMask = columnMask
        let ai = colShift >= 0 ? aim & colMask : aim % cols, aj = colShift >= 0 ? aim >> colShift : aim / cols
        let si = colShift >= 0 ? start & colMask : start % cols, sj = colShift >= 0 ? start >> colShift : start / cols
        let cell = self.cell, de = Self.diagonalStep - 1, diagonal = cell * Self.diagonalStep
        let ox = originX, oz = originZ, swx = sampleWidthX, swz = sampleWidthZ, tx = target.x, tz = target.y
        visits[start] = Visit(cost: 0, parent: -1, opened: stamp, closed: 0)
        rq.push(node: Int32(start), score: Self.octileH(si, sj, ai, aj, cell, de, slack), cost: 0)
        var best = start, expanded = 0, reached = false, bestDistance = Float.infinity, bestCost = Float.infinity
        while rq.count > 0 {
            let top = rq.pop(), c = Int(top.node), kc = visits[c]
            if kc.closed == stamp || top.cost > kc.cost { continue }
            if expanded >= maxExpanded { break }
            visits[c].closed = stamp; expanded &+= 1
            let j = colShift >= 0 ? c >> colShift : c / cols, i = colShift >= 0 ? c & colMask : c - j * cols
            if trackBest {
                let qx = (ox + (Float(i) + 0.5) * swx) - tx, qz = (oz + (Float(j) + 0.5) * swz) - tz, d = qx * qx + qz * qz
                if d < bestDistance || (d == bestDistance && (top.cost < bestCost || (top.cost == bestCost && c < best))) { best = c; bestDistance = d; bestCost = top.cost }
            }
            if singleGoal >= 0 { if c == singleGoal { best = c; reached = true; break } }
            else if goals.contains(c) { best = c; reached = true; break }
            let mask = edges[c], sc = top.cost + cell, dc = top.cost + diagonal
            if mask & 1 != 0 { let n = c &+ 1, kn = visits[n]; if kn.closed != stamp && (kn.opened != stamp || sc < kn.cost) { visits[n] = Visit(cost: sc, parent: top.node, opened: stamp, closed: kn.closed); rq.push(node: Int32(n), score: sc + Self.octileH(i &+ 1, j, ai, aj, cell, de, slack), cost: sc) } }
            if mask & 2 != 0 { let n = c &- 1, kn = visits[n]; if kn.closed != stamp && (kn.opened != stamp || sc < kn.cost) { visits[n] = Visit(cost: sc, parent: top.node, opened: stamp, closed: kn.closed); rq.push(node: Int32(n), score: sc + Self.octileH(i &- 1, j, ai, aj, cell, de, slack), cost: sc) } }
            if mask & 4 != 0 { let n = c &+ cols, kn = visits[n]; if kn.closed != stamp && (kn.opened != stamp || sc < kn.cost) { visits[n] = Visit(cost: sc, parent: top.node, opened: stamp, closed: kn.closed); rq.push(node: Int32(n), score: sc + Self.octileH(i, j &+ 1, ai, aj, cell, de, slack), cost: sc) } }
            if mask & 8 != 0 { let n = c &- cols, kn = visits[n]; if kn.closed != stamp && (kn.opened != stamp || sc < kn.cost) { visits[n] = Visit(cost: sc, parent: top.node, opened: stamp, closed: kn.closed); rq.push(node: Int32(n), score: sc + Self.octileH(i, j &- 1, ai, aj, cell, de, slack), cost: sc) } }
            if mask & 16 != 0 { let n = c &+ cols &+ 1, kn = visits[n]; if kn.closed != stamp && (kn.opened != stamp || dc < kn.cost) { visits[n] = Visit(cost: dc, parent: top.node, opened: stamp, closed: kn.closed); rq.push(node: Int32(n), score: dc + Self.octileH(i &+ 1, j &+ 1, ai, aj, cell, de, slack), cost: dc) } }
            if mask & 32 != 0 { let n = c &+ cols &- 1, kn = visits[n]; if kn.closed != stamp && (kn.opened != stamp || dc < kn.cost) { visits[n] = Visit(cost: dc, parent: top.node, opened: stamp, closed: kn.closed); rq.push(node: Int32(n), score: dc + Self.octileH(i &- 1, j &+ 1, ai, aj, cell, de, slack), cost: dc) } }
            if mask & 64 != 0 { let n = c &- cols &+ 1, kn = visits[n]; if kn.closed != stamp && (kn.opened != stamp || dc < kn.cost) { visits[n] = Visit(cost: dc, parent: top.node, opened: stamp, closed: kn.closed); rq.push(node: Int32(n), score: dc + Self.octileH(i &+ 1, j &- 1, ai, aj, cell, de, slack), cost: dc) } }
            if mask & 128 != 0 { let n = c &- cols &- 1, kn = visits[n]; if kn.closed != stamp && (kn.opened != stamp || dc < kn.cost) { visits[n] = Visit(cost: dc, parent: top.node, opened: stamp, closed: kn.closed); rq.push(node: Int32(n), score: dc + Self.octileH(i &- 1, j &- 1, ai, aj, cell, de, slack), cost: dc) } }
        }
        work += expanded; lastExpanded = expanded
        return (best, reached)
    }
    private func closestCells(in slot: Int, label: Int32, target: SIMD2<Float>, out: inout [Int32]) {
        out.removeAll(keepingCapacity: true)
        let cols = columns, colShift = columnShift, colMask = columnMask
        let ox = originX, oz = originZ, swx = sampleWidthX, swz = sampleWidthZ, tx = target.x, tz = target.y
        let li = Int(label), lo = componentCache[slot].offsets[li], hi = componentCache[slot].offsets[li + 1]
        var cells: [Int32] = []; swap(&cells, &componentCache[slot].cells); defer { swap(&cells, &componentCache[slot].cells) }
        var bestDistance = Float.infinity
        for idx in lo..<hi {
            let cellId = cells[idx], c = Int(cellId)
            let j = colShift >= 0 ? c >> colShift : c / cols, i = colShift >= 0 ? c & colMask : c - j * cols
            let qx = (ox + (Float(i) + 0.5) * swx) - tx, qz = (oz + (Float(j) + 0.5) * swz) - tz, d = qx * qx + qz * qz
            if d < bestDistance { bestDistance = d; out.removeAll(keepingCapacity: true); out.append(cellId) }
            else if d == bestDistance { out.append(cellId) }
        }
    }
    private func search(from start: Int, goals: [Int], aim: Int, slack: Float, target: SIMD2<Float>, radius r: Float, maxExpanded: Int) -> (end: Int, reached: Bool) {
        let stamp = nextSearchGeneration()
        var visits: [Visit] = [], heap = LoomPathHeap()
        swap(&visits, &self.visits)
        swap(&heap, &self.heap)
        defer {
            swap(&visits, &self.visits)
            swap(&heap, &self.heap)
        }
        heap.removeAll()
        let ai = aim % columns, aj = aim / columns
        let cell = self.cell, columns = self.columns, rows = self.rows, clearance = self.clearance
        let steps = Steps(self, radius: r)
        let diagonal = cell * Self.diagonalStep
        func heuristic(_ i: Int, _ j: Int) -> Float {
            let dx = abs(i - ai), dz = abs(j - aj)
            return max(0, cell * (Float(max(dx, dz)) + (Self.diagonalStep - 1) * Float(min(dx, dz))) - slack)
        }
        visits[start].cost = 0
        visits[start].parent = -1
        visits[start].opened = stamp
        heap.push(node: Int32(start), score: heuristic(start % columns, start / columns), cost: 0)
        var best = start
        var bestDistance = Float.infinity
        var bestCost = Float.infinity
        var expanded = 0
        var reached = false
        let neighbours = Self.neighbours
        while !heap.isEmpty {
            let top = heap.pop()
            let c = Int(top.node)
            if visits[c].closed == stamp || top.cost > visits[c].cost { continue }
            if expanded >= maxExpanded { break }
            visits[c].closed = stamp
            expanded += 1
            let j = c / columns, i = c - j * columns
            let q = SIMD2(centerX(i), centerZ(j)) - target
            let d = q.x * q.x + q.y * q.y
            if d < bestDistance || (d == bestDistance && (top.cost < bestCost || (top.cost == bestCost && c < best))) {
                best = c
                bestDistance = d
                bestCost = top.cost
            }
            if goals.contains(c) {
                best = c
                reached = true
                break
            }
            let room = clearance[c]
            for direction in 0..<8 {
                let ni = i + neighbours[direction].0, nj = j + neighbours[direction].1
                guard ni >= 0, ni < columns, nj >= 0, nj < rows else { continue }
                let n = nj * columns + ni
                guard clearance[n] >= r else { continue }
                let known = visits[n]
                if known.closed == stamp { continue }
                let cost = top.cost + (direction < 4 ? cell : diagonal)
                if known.opened == stamp && cost >= known.cost { continue }
                guard steps.areOpen(room, clearance[n], direction: direction) || edgeClear(c, n, r) else { continue }
                visits[n] = Visit(cost: cost, parent: Int32(c), opened: stamp, closed: known.closed)
                heap.push(node: Int32(n), score: cost + heuristic(ni, nj), cost: cost)
            }
        }
        work += expanded
        lastExpanded = expanded
        return (best, reached)
    }

    public func path(from: SIMD2<Float>, to: SIMD2<Float>, radius: Float, maxExpanded: Int = 20_000, smoothingWork: Int = 50_000) -> LoomNavPath? {
        guard from.x.isFinite, from.y.isFinite, to.x.isFinite, to.y.isFinite else { return nil }
        lastExpanded = 0
        let r = self.radius(radius), a = clamp(from), b = clamp(to)
        if blocked.isEmpty { work += 2; return LoomNavPath(points: a == b ? [a] : [a, b], reached: b == to) }
        let fa = evaluate(a), fb = evaluate(b)
        if segmentClear(a, b, r, fa, fb) { return LoomNavPath(points: a == b ? [a] : [a, b], reached: b == to) }
        guard let start = startCell(a, r, fa) else { return nil }
        let exits = visibleCells(b, r, fb), goals: [Int], aim: Int, slack: Float
        if exits.isEmpty { guard let near = nearestWalkable(b, r) else { return nil }; goals = [near]; aim = near; slack = 0 }
        else { goals = exits; aim = cellIndex(b); slack = cell * Self.diagonalStep }
        let rBits = r.bitPattern, limitExpanded = max(1, maxExpanded)
        var slot = cachedComponentSlot(rBits)
        if slot == nil && lastPathVersion == version && lastPathRadiusBits == rBits && cellCount <= 65_536 { slot = ensureComponents(r) }
        lastPathVersion = version; lastPathRadiusBits = rBits
        let end: Int, reached: Bool
        if let slot {
            let sl = componentCache[slot].labels[start]; var goalReachable = false
            if sl >= 0 { for g in goals where componentCache[slot].labels[g] == sl { goalReachable = true; break } }
            if sl >= 0 && !goalReachable && Int(componentCache[slot].sizes[Int(sl)]) <= limitExpanded {
                var scratch: [Int32] = []; swap(&scratch, &pathQueryScratch)
                closestCells(in: slot, label: sl, target: b, out: &scratch)
                if scratch.count == 1 {
                    let targetCell = Int(scratch[0]); swap(&scratch, &pathQueryScratch)
                    (end, _) = searchWithEdges(from: start, goals: [], singleGoal: targetCell, trackBest: false, aim: aim, slack: slack, target: b, slot: slot, maxExpanded: limitExpanded); reached = false
                } else {
                    swap(&scratch, &pathQueryScratch)
                    (end, reached) = searchWithEdges(from: start, goals: goals, singleGoal: goals.count == 1 ? goals[0] : -1, trackBest: true, aim: aim, slack: slack, target: b, slot: slot, maxExpanded: limitExpanded)
                }
            } else {
                let track = !(sl >= 0 && goalReachable && Int(componentCache[slot].sizes[Int(sl)]) <= limitExpanded)
                (end, reached) = searchWithEdges(from: start, goals: goals, singleGoal: goals.count == 1 ? goals[0] : -1, trackBest: track, aim: aim, slack: slack, target: b, slot: slot, maxExpanded: limitExpanded)
            }
        } else { (end, reached) = search(from: start, goals: goals, aim: aim, slack: slack, target: b, radius: r, maxExpanded: limitExpanded) }
        var chain: [Int] = []
        var cursor = end
        while cursor >= 0 && chain.count < cellCount {
            chain.append(cursor)
            cursor = cursor == start ? -1 : Int(visits[cursor].parent)
        }
        var points: [SIMD2<Float>] = [a]
        for c in chain.reversed() {
            let p = center(c)
            if p != points[points.count - 1] { points.append(p) }
        }
        let exact = reached && !exits.isEmpty
        if exact && b != points[points.count - 1] { points.append(b) }
        let limit = work + max(0, smoothingWork)
        return LoomNavPath(points: smooth(points, r, limit: limit), reached: exact && b == to)
    }

    func smooth(_ points: [SIMD2<Float>], _ r: Float, limit: Int) -> [SIMD2<Float>] {
        guard points.count > 2 else { return points }
        let values = points.map { evaluate($0) }
        var out: [SIMD2<Float>] = [points[0]]
        var anchor = 0
        while anchor < points.count - 1 {
            var next = anchor + 1
            var j = anchor + 2
            while j < points.count, work < limit, segmentClear(points[anchor], points[j], r, values[anchor], values[j], limit: limit) {
                next = j
                j += 1
            }
            if points[next] != out[out.count - 1] { out.append(points[next]) }
            anchor = next
        }
        return out
    }

    @inline(__always) private func cachedComponentSlot(_ rBits: UInt32) -> Int? {
        if componentCacheVersion != version { return nil }
        if lastComponentSlot >= 0 && lastComponentSlot < componentCache.count && componentCache[lastComponentSlot].radiusBits == rBits {
            componentClock += 1; componentCache[lastComponentSlot].lastUse = componentClock; return lastComponentSlot
        }
        for idx in 0..<componentCache.count where componentCache[idx].radiusBits == rBits {
            componentClock += 1; componentCache[idx].lastUse = componentClock; lastComponentSlot = idx; return idx
        }
        return nil
    }
    private func monotonicDecision(start: Int, exits: [Int], radius r: Float) -> Bool? {
        if componentCacheVersion != version { return nil }
        for idx in 0..<componentCache.count {
            let er = componentCache[idx].radius, sl = componentCache[idx].labels[start]
            if er <= r { if sl < 0 { return false }; var m = false; for ex in exits where componentCache[idx].labels[ex] == sl { m = true; break }; if !m { return false } }
            if er >= r && sl >= 0 { for ex in exits where componentCache[idx].labels[ex] == sl { return true } }
        }
        return nil
    }
    private func ensureComponents(_ r: Float) -> Int {
        let rBits = r.bitPattern
        if componentCacheVersion != version { componentCache.removeAll(keepingCapacity: true); componentCacheVersion = version; lastComponentSlot = -1 }
        else if let idx = cachedComponentSlot(rBits) { return idx }
        let maxEntries = cellCount > 65536 ? 2 : 4, slot: Int
        if componentCache.count < maxEntries {
            componentCache.append(ComponentEntry(radiusBits: rBits, radius: r, lastUse: 0, labels: [], edges: [], passMask: [], safeMask: [], sizes: [], offsets: [], cells: []))
            slot = componentCache.count - 1
        } else {
            var evict = 0; for idx in 1..<componentCache.count where componentCache[idx].lastUse < componentCache[evict].lastUse { evict = idx }; slot = evict
        }
        let count = cellCount, cols = columns, rows = self.rows, colShift = columnShift, colMask = columnMask
        let wordCount = (count + 63) >> 6, clearance = self.clearance, steps = Steps(self, radius: r), diagSafe = steps.diagonal
        var passMask: [UInt64] = []; swap(&passMask, &componentCache[slot].passMask); if passMask.count != wordCount { passMask = [UInt64](repeating: 0, count: wordCount) }
        var safeMask: [UInt64] = []; swap(&safeMask, &componentCache[slot].safeMask); if safeMask.count != wordCount { safeMask = [UInt64](repeating: 0, count: wordCount) }
        for w in 0..<wordCount {
            let base = w << 6, limit = min(64, count - base); var pm: UInt64 = 0, sm: UInt64 = 0
            for b in 0..<limit { let cl = clearance[base &+ b]; if cl >= r { let bit: UInt64 = 1 &<< b; pm |= bit; if cl >= diagSafe { sm |= bit } } }
            passMask[w] = pm; safeMask[w] = sm
        }
        var labels: [Int32] = []; swap(&labels, &componentCache[slot].labels)
        if labels.count != count { labels = [Int32](repeating: -1, count: count) } else { for c in 0..<count { labels[c] = -1 } }
        var edges: [UInt8] = []; swap(&edges, &componentCache[slot].edges)
        if edges.count != count { edges = [UInt8](repeating: 0, count: count) } else { for c in 0..<count { edges[c] = 0 } }
        for w in 0..<wordCount {
            var bits = passMask[w]; if bits == 0 { continue }; let smW = safeMask[w], base = w << 6
            while bits != 0 {
                let b = bits.trailingZeroBitCount; bits &= bits &- 1
                let c = base &+ b, j = colShift >= 0 ? c >> colShift : c / cols, i = colShift >= 0 ? c & colMask : c - j * cols
                let cSafe = (smW & (1 &<< b)) != 0, room = clearance[c]
                if i + 1 < cols { let n = c &+ 1, nw = n >> 6, nb: UInt64 = 1 &<< (n & 63); if (passMask[nw] & nb) != 0 && ((cSafe && (safeMask[nw] & nb) != 0) || steps.areOpen(room, clearance[n], direction: 0) || edgeClear(c, n, r)) { edges[c] |= 1; edges[n] |= 2 } }
                if j + 1 < rows {
                    let n = c &+ cols, nw = n >> 6, nb: UInt64 = 1 &<< (n & 63)
                    if (passMask[nw] & nb) != 0 && ((cSafe && (safeMask[nw] & nb) != 0) || steps.areOpen(room, clearance[n], direction: 2) || edgeClear(c, n, r)) { edges[c] |= 4; edges[n] |= 8 }
                    if i + 1 < cols { let nd = n &+ 1, dw = nd >> 6, db: UInt64 = 1 &<< (nd & 63); if (passMask[dw] & db) != 0 && ((cSafe && (safeMask[dw] & db) != 0) || steps.areOpen(room, clearance[nd], direction: 4) || edgeClear(c, nd, r)) { edges[c] |= 16; edges[nd] |= 128 } }
                    if i > 0 { let nd = n &- 1, dw = nd >> 6, db: UInt64 = 1 &<< (nd & 63); if (passMask[dw] & db) != 0 && ((cSafe && (safeMask[dw] & db) != 0) || steps.areOpen(room, clearance[nd], direction: 5) || edgeClear(c, nd, r)) { edges[c] |= 32; edges[nd] |= 64 } }
                }
            }
        }
        var sizes: [Int32] = []; swap(&sizes, &componentCache[slot].sizes); sizes.removeAll(keepingCapacity: true)
        var offsets: [Int] = []; swap(&offsets, &componentCache[slot].offsets); offsets.removeAll(keepingCapacity: true)
        var cells: [Int32] = []; swap(&cells, &componentCache[slot].cells); cells.removeAll(keepingCapacity: true)
        if cells.capacity < count { cells.reserveCapacity(count) }
        var label: Int32 = 0
        for w in 0..<wordCount {
            var bits = passMask[w]; if bits == 0 { continue }; let base = w << 6
            while bits != 0 {
                let b = bits.trailingZeroBitCount; bits &= bits &- 1; let seed = base &+ b; if labels[seed] >= 0 { continue }
                let startOffset = cells.count; offsets.append(startOffset); labels[seed] = label; cells.append(Int32(seed)); var head = startOffset
                while head < cells.count {
                    let c = Int(cells[head]); head &+= 1; let m = edges[c]
                    if m & 1 != 0 { let n = c &+ 1; if labels[n] < 0 { labels[n] = label; cells.append(Int32(n)) } }; if m & 2 != 0 { let n = c &- 1; if labels[n] < 0 { labels[n] = label; cells.append(Int32(n)) } }
                    if m & 4 != 0 { let n = c &+ cols; if labels[n] < 0 { labels[n] = label; cells.append(Int32(n)) } }; if m & 8 != 0 { let n = c &- cols; if labels[n] < 0 { labels[n] = label; cells.append(Int32(n)) } }
                    if m & 16 != 0 { let n = c &+ cols &+ 1; if labels[n] < 0 { labels[n] = label; cells.append(Int32(n)) } }; if m & 32 != 0 { let n = c &+ cols &- 1; if labels[n] < 0 { labels[n] = label; cells.append(Int32(n)) } }
                    if m & 64 != 0 { let n = c &- cols &+ 1; if labels[n] < 0 { labels[n] = label; cells.append(Int32(n)) } }; if m & 128 != 0 { let n = c &- cols &- 1; if labels[n] < 0 { labels[n] = label; cells.append(Int32(n)) } }
                }
                let cc = cells.count - startOffset; sizes.append(Int32(cc)); work += cc; label += 1
            }
        }
        offsets.append(cells.count); work += count; componentClock += 1; lastComponentSlot = slot
        componentCache[slot] = ComponentEntry(radiusBits: rBits, radius: r, lastUse: componentClock, labels: labels, edges: edges, passMask: passMask, safeMask: safeMask, sizes: sizes, offsets: offsets, cells: cells)
        return slot
    }
    @inline(__always) private func farTolerance(_ value: Float, _ radius: Float) -> Double {
        let far = max(abs(originX), abs(originZ), abs(originX + sizeX), abs(originZ + sizeZ), abs(value), abs(radius))
        return Double(far.ulp) * 8
    }
    @inline(__always) private func safelyInside(_ p: SIMD2<Float>, _ ci: Int, _ cj: Int, _ c: Int, _ r: Float) -> Bool {
        let raw = clearance[c], m = Double(raw) - Double(r) - farTolerance(raw, r); if m <= 0 { return false }
        let dx = Double(p.x) - Double(centerX(ci)), dz = Double(p.y) - Double(centerZ(cj))
        return m * m > (dx * dx + dz * dz) * 1.001
    }
    public func reachable(from: SIMD2<Float>, to: SIMD2<Float>, radius: Float) -> Bool {
        guard from.x.isFinite, from.y.isFinite, to.x.isFinite, to.y.isFinite else { return false }
        let r = self.radius(radius), a = clamp(from), b = clamp(to); guard b == to else { return false }
        if blocked.isEmpty { work += 2; return true }; if a == b { return evaluate(a) >= r }
        if let slot = cachedComponentSlot(r.bitPattern) {
            let ai = column(a.x), aj = row(a.y), ac = aj * columns + ai, bi = column(b.x), bj = row(b.y), bc = bj * columns + bi
            let la = componentCache[slot].labels[ac]
            if la >= 0 && la == componentCache[slot].labels[bc] && safelyInside(a, ai, aj, ac, r) && safelyInside(b, bi, bj, bc, r) { return true }
            let fb = evaluate(b); if fb < r { return false }; let fa = evaluate(a)
            if fa >= r { let dx = Double(b.x) - Double(a.x), dz = Double(b.y) - Double(a.y), m = Double(min(fa, fb)) - Double(r); if 4 * m * m >= dx * dx + dz * dz { return true } }
            if let start = startCell(a, r, fa) { let sl = componentCache[slot].labels[start]; if sl >= 0 && hasMatchingVisibleExit(b, r, fb, slot: slot, targetLabel: sl) { return true } }
            return fa >= r && segmentClear(a, b, r, fa, fb)
        }
        let fb = evaluate(b); if fb < r { return false }; let fa = evaluate(a)
        if fa >= r && segmentClear(a, b, r, fa, fb) { return true }
        guard let start = startCell(a, r, fa) else { return false }
        let exits = visibleCells(b, r, fb); guard !exits.isEmpty else { return false }
        if let decided = monotonicDecision(start: start, exits: exits, radius: r) { return decided }
        let slot = ensureComponents(r), sl = componentCache[slot].labels[start]; if sl < 0 { return false }
        return exits.contains { componentCache[slot].labels[$0] == sl }
    }
    public func nearestFree(_ point: SIMD2<Float>, radius: Float) -> SIMD2<Float>? {
        guard point.x.isFinite, point.y.isFinite else { return nil }
        let r = self.radius(radius), p = clamp(point)
        if open.isEmpty {
            let ci = column(p.x), cj = row(p.y), raw = clearance[cj * columns + ci], tol = farTolerance(raw, r), m = Double(raw) - Double(r)
            let dx = Double(p.x) - Double(centerX(ci)), dz = Double(p.y) - Double(centerZ(cj)), d2 = (dx * dx + dz * dz) * 1.001
            if m > tol { let sm = m - tol; if sm * sm > d2 { return p } }
            if m < -tol { let sm = -m - tol; if sm * sm > d2 { return nearestWalkable(p, r, ci: ci, cj: cj).map { center($0) } } }
        }
        if evaluate(p) >= r { return p }
        return nearestWalkable(p, r).map { center($0) }
    }
}
