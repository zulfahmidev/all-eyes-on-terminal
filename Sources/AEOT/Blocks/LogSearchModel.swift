import AppKit
import AEOTCore
import Observation

/// ⌘F "find in output" for one tab: query, options, matches across blocks, current match.
@MainActor
@Observable
final class LogSearchModel {
    struct Hit: Equatable {
        var blockID: Int
        var match: LogSearch.Match
    }

    var isVisible = false
    var query = "" { didSet { if query != oldValue { needsUpdate = true } } }
    var regex = false { didSet { if regex != oldValue { needsUpdate = true } } }
    var caseSensitive = false { didSet { if caseSensitive != oldValue { needsUpdate = true } } }
    /// Search only the selected blocks.
    var selectedOnly = false { didSet { if selectedOnly != oldValue { needsUpdate = true } } }
    /// Bumped to (re)focus the find field.
    private(set) var focusRequest = 0
    private(set) var hits: [Hit] = []
    private(set) var current = 0
    private(set) var error: String?
    @ObservationIgnored var needsUpdate = false

    var currentHit: Hit? { hits.indices.contains(current) ? hits[current] : nil }
    /// Scroll id of the line holding the current match.
    static let currentLineID = "aeot-find-current-line"

    func open() {
        isVisible = true
        focusRequest += 1
    }

    func close() {
        isVisible = false
        hits = []
        hitsByBlock = [:]
        error = nil
        cache = [:]
        cacheQuery = nil
    }

    /// Matches per block, for drawing (one lookup per block instead of filtering all hits).
    private(set) var hitsByBlock: [Int: [LogSearch.Match]] = [:]
    /// Results per block, reused while the block's lines and the query are unchanged (only
    /// the streaming block is searched again on new output).
    @ObservationIgnored private var cache: [Int: (version: Int, result: LogSearch.Result)] = [:]
    @ObservationIgnored private var cacheQuery: String?
    @ObservationIgnored private var tooSlow = false

    /// Recomputes the matches (call after typing, option changes, or new output).
    func update(blocks: [BlockSnapshot], selected: [Int]) {
        needsUpdate = false
        guard isVisible, !query.isEmpty else {
            hits = []; hitsByBlock = [:]; error = nil; current = 0; cache = [:]; cacheQuery = nil
            return
        }
        let queryKey = "\(regex ? 1 : 0)\(caseSensitive ? 1 : 0)\(query)"
        if queryKey != cacheQuery { cache = [:]; cacheQuery = queryKey; tooSlow = false }
        // A regex that was too slow isn't run again on new output, only once it is changed.
        if tooSlow { hits = []; hitsByBlock = [:]; error = LogSearch.tooSlowError; current = 0; return }
        var all: [Hit] = []
        var byBlock: [Int: [LogSearch.Match]] = [:]
        var problem: String?
        var live = Set<Int>()
        for block in blocks where !selectedOnly || selected.contains(block.id) {
            live.insert(block.id)
            let result: LogSearch.Result
            if let c = cache[block.id], c.version == block.version {
                result = c.result
            } else {
                result = LogSearch.find(query, in: block.lines.map { $0.map(\.text).joined() }, regex: regex, caseSensitive: caseSensitive)
                cache[block.id] = (block.version, result)
            }
            problem = problem ?? result.error
            // Stop at the first block where the regex is too slow (each try costs the time limit).
            if result.error == LogSearch.tooSlowError { problem = result.error; break }
            if !result.matches.isEmpty { byBlock[block.id] = result.matches }
            all += result.matches.map { Hit(blockID: block.id, match: $0) }
        }
        cache = cache.filter { live.contains($0.key) }
        if problem == LogSearch.tooSlowError { tooSlow = true }
        let previous = currentHit
        hits = all
        hitsByBlock = byBlock
        error = problem
        // Keep the current match where it was, else start from the newest output.
        if let previous, let i = all.firstIndex(of: previous) { current = i } else { current = max(all.count - 1, 0) }
    }

    func next() { if !hits.isEmpty { current = (current + 1) % hits.count } }
    func previous() { if !hits.isEmpty { current = (current - 1 + hits.count) % hits.count } }

    func matches(in blockID: Int) -> [LogSearch.Match] {
        guard isVisible else { return [] }
        return hitsByBlock[blockID] ?? []
    }
}
