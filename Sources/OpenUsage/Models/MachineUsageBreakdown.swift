import CryptoKit
import Foundation

/// The snapshot-freshness verdict the Fleet machines header renders. The view maps each case to text
/// and picks the notice tint from `isNotice`.
enum MachineUsageFreshness: Equatable, Sendable {
    /// A first refresh is in flight and there is nothing to show yet.
    case refreshing
    /// No snapshot URL is configured.
    case unconfigured
    /// The last refresh failed; carries the friendly error message.
    case error(String)
    /// A cached snapshot is older than the freshness window; carries when it was generated.
    case stale(Date)
    /// A live snapshot generated at the given time.
    case fresh(Date)
    /// Nothing to show (no snapshot, no error, configured) - the header stays empty.
    case none

    /// Whether the header should render this in the notice tint rather than the quiet secondary tint.
    var isNotice: Bool {
        switch self {
        case .unconfigured, .error, .stale: true
        case .refreshing, .fresh, .none: false
        }
    }
}

enum MachineUsageProjectAttribution: Equatable, Sendable {
    case available(attributedRows: Int, totalRows: Int)
    case unavailable
}

struct MachineUsageSourceSummary: Identifiable, Equatable, Sendable {
    let source: MachineUsageSource
    let totalTokens: Int64
    let costUSD: Double
    let rowCount: Int
    let projectAttribution: MachineUsageProjectAttribution

    var id: String { source.id }
    var hasUsage: Bool { totalTokens > 0 || costUSD > 0 }
}

struct MachineUsageProjectSummary: Identifiable, Equatable, Sendable {
    let name: String
    let totalTokens: Int64
    let costUSD: Double
    let rowCount: Int
    let sourceCount: Int
    let worktrees: [String]

    var id: String { name }
}

struct MachineUsageBreakdown: Equatable, Sendable {
    let totalTokens: Int64
    let costUSD: Double
    let rowCount: Int
    let attributedRowCount: Int
    let sourceCount: Int
    let unsupportedSourceCount: Int
    let machines: [MachineUsageSummary]
    let sources: [MachineUsageSourceSummary]
    let projects: [MachineUsageProjectSummary]
}

struct MachineUsageProjectCatalog: Equatable, Sendable {
    struct Resolution: Equatable, Hashable, Sendable {
        let canonicalProject: String
        let worktree: String?
    }

    static let empty = MachineUsageProjectCatalog(resolutions: [:])

    let resolutions: [String: Resolution]

    func resolve(_ project: String) -> Resolution {
        if let exact = resolutions[project] { return exact }
        guard Self.looksPathDerived(project) else {
            return Resolution(canonicalProject: project, worktree: nil)
        }

        let suffixMatches = Dictionary(grouping: resolutions.values, by: \.canonicalProject)
            .keys
            .filter { project.hasSuffix("-\($0)") }
        if let longestLength = suffixMatches.map(\.count).max() {
            let longest = suffixMatches.filter { $0.count == longestLength }
            if longest.count == 1, let canonical = longest.first {
                return Resolution(canonicalProject: canonical, worktree: nil)
            }
        }

        let digest = SHA256.hash(data: Data(project.utf8))
            .prefix(4)
            .map { String(format: "%02x", $0) }
            .joined()
        return Resolution(canonicalProject: "Private project \(digest)", worktree: nil)
    }

    private static func looksPathDerived(_ project: String) -> Bool {
        project.hasPrefix("-")
            || project.hasPrefix("/")
            || project.hasPrefix("~/")
            || project.range(of: #"^[A-Za-z]:[\\/]"#, options: .regularExpression) != nil
    }
}

enum LocalGitWorktreeCatalog {
    /// Bounded, read-only discovery: immediate repositories under `~/Projects`, plus worktree
    /// metadata already registered inside each repository. Paths stay in memory and never enter the
    /// Usage Hub snapshot, cache, logs, or repository.
    static func discover(
        projectsRoot: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Projects"),
        projectLabels: [String] = [],
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        files: FileManager = .default
    ) -> MachineUsageProjectCatalog {
        var candidates: [String: Set<MachineUsageProjectCatalog.Resolution>] = [:]
        func record(_ label: String, _ resolution: MachineUsageProjectCatalog.Resolution) {
            candidates[label, default: []].insert(resolution)
        }
        func encodedPath(_ url: URL) -> String {
            url.standardizedFileURL.path.replacingOccurrences(of: "/", with: "-")
        }
        func isDirectory(_ url: URL) -> Bool {
            (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        }
        func isGitRoot(_ url: URL) -> Bool {
            files.fileExists(atPath: url.appendingPathComponent(".git").path)
        }
        func repositoryResolution(for repository: URL) -> MachineUsageProjectCatalog.Resolution {
            let dotGit = repository.appendingPathComponent(".git")
            var isDirectory: ObjCBool = false
            guard files.fileExists(atPath: dotGit.path, isDirectory: &isDirectory), !isDirectory.boolValue,
                  let text = try? String(contentsOf: dotGit, encoding: .utf8),
                  text.hasPrefix("gitdir:"),
                  let metadataPath = text.split(separator: ":", maxSplits: 1).last?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                  !metadataPath.isEmpty
            else {
                return .init(canonicalProject: repository.lastPathComponent, worktree: nil)
            }
            let metadata = URL(fileURLWithPath: metadataPath)
            let mainRepository = metadata
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            return .init(
                canonicalProject: mainRepository.lastPathComponent,
                worktree: repository.lastPathComponent
            )
        }
        func recordRepository(_ repository: URL, exactLabel: String? = nil) {
            let resolution = repositoryResolution(for: repository)
            record(resolution.canonicalProject, .init(canonicalProject: resolution.canonicalProject, worktree: nil))
            record(encodedPath(repository), resolution)
            if let exactLabel { record(exactLabel, resolution) }

            let gitDirectory = repository.appendingPathComponent(".git")
            var gitIsDirectory: ObjCBool = false
            guard files.fileExists(atPath: gitDirectory.path, isDirectory: &gitIsDirectory),
                  gitIsDirectory.boolValue
            else { return }
            let metadataRoot = gitDirectory.appendingPathComponent("worktrees")
            let metadataEntries = (try? files.contentsOfDirectory(
                at: metadataRoot,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )) ?? []
            for metadata in metadataEntries {
                let gitdirFile = metadata.appendingPathComponent("gitdir")
                guard let text = try? String(contentsOf: gitdirFile, encoding: .utf8),
                      let firstLine = text.split(whereSeparator: \.isNewline).first
                else { continue }
                let worktreeRoot = URL(fileURLWithPath: String(firstLine)).deletingLastPathComponent()
                let label = worktreeRoot.lastPathComponent
                guard !label.isEmpty else { continue }
                let worktreeResolution = MachineUsageProjectCatalog.Resolution(
                    canonicalProject: resolution.canonicalProject,
                    worktree: label
                )
                record(label, worktreeResolution)
                record(encodedPath(worktreeRoot), worktreeResolution)
            }
        }

        if isGitRoot(projectsRoot) { recordRepository(projectsRoot) }
        let repositories = (try? files.contentsOfDirectory(
            at: projectsRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        for repository in repositories.sorted(by: { $0.path < $1.path }) {
            guard (try? repository.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else {
                continue
            }
            guard isGitRoot(repository) else { continue }
            recordRepository(repository)
        }

        var directoryCache: [String: [URL]] = [:]
        func children(of directory: URL) -> [URL] {
            if let cached = directoryCache[directory.path] { return cached }
            let contents = ((try? files.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )) ?? []).filter(isDirectory)
            directoryCache[directory.path] = contents
            return contents
        }
        func matchingHomePaths(for label: String) -> [URL] {
            let homePrefix = encodedPath(homeDirectory)
            guard label.hasPrefix(homePrefix + "-") else { return [] }
            let remainder = String(label.dropFirst(homePrefix.count + 1))
            let protectedRoots = ["Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures"]
            guard !protectedRoots.contains(where: { remainder == $0 || remainder.hasPrefix($0 + "-") }) else {
                return []
            }
            func walk(_ directory: URL, remainder: String, depth: Int) -> [URL] {
                guard depth <= 8 else { return [] }
                return children(of: directory).flatMap { child -> [URL] in
                    let name = child.lastPathComponent
                    if remainder == name { return [child] }
                    guard remainder.hasPrefix(name + "-") else { return [] }
                    return walk(child, remainder: String(remainder.dropFirst(name.count + 1)), depth: depth + 1)
                }
            }
            return walk(homeDirectory, remainder: remainder, depth: 1)
        }
        func enclosingRepository(for path: URL) -> URL? {
            var candidate = path.standardizedFileURL
            let homePath = homeDirectory.standardizedFileURL.path
            while candidate.path.hasPrefix(homePath) {
                if isGitRoot(candidate) { return candidate }
                let parent = candidate.deletingLastPathComponent()
                guard parent.path != candidate.path else { break }
                candidate = parent
            }
            return nil
        }
        for label in Set(projectLabels) {
            let matches = Set(matchingHomePaths(for: label).compactMap(enclosingRepository))
            guard matches.count == 1, let repository = matches.first else { continue }
            recordRepository(repository, exactLabel: label)
        }
        let resolutions = candidates.compactMapValues { matches in
            matches.count == 1 ? matches.first : nil
        }
        return MachineUsageProjectCatalog(resolutions: resolutions)
    }
}

enum MachineUsageBreakdownAggregator {
    static func make(
        snapshot: MachineUsageSnapshot,
        period: MachineUsagePeriod,
        projectCatalog: MachineUsageProjectCatalog = .empty,
        now: Date = Date()
    ) -> MachineUsageBreakdown {
        let calendar = MachineUsageDay.calendar
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -(period.dayCount - 1), to: today) ?? today

        var sourcesByID: [String: MachineUsageSource] = [:]
        for source in snapshot.sources where source.id != "reader" {
            guard MachineUsageMachine(rawValue: source.machine) != nil, sourcesByID[source.id] == nil else {
                continue
            }
            sourcesByID[source.id] = source
        }

        let scopedSources = Array(sourcesByID.values)
        let scopedSourceIDs = Set(scopedSources.map(\.id))
        let rows = snapshot.rows.filter { row in
            guard scopedSourceIDs.contains(row.sourceID),
                  let day = MachineUsageDay.date(from: row.date)
            else { return false }
            return day >= start && day <= today
        }

        var sourceRows: [String: [MachineUsageRow]] = [:]
        for row in rows { sourceRows[row.sourceID, default: []].append(row) }

        let sourceSummaries = scopedSources.map { source in
            let rows = sourceRows[source.id] ?? []
            let totals = sum(rows)
            let attributed = rows.filter { normalizedProject($0.project) != nil }.count
            let attribution: MachineUsageProjectAttribution = source.agent.lowercased() == "claude"
                ? .available(attributedRows: attributed, totalRows: rows.count)
                : .unavailable
            return MachineUsageSourceSummary(
                source: source,
                totalTokens: totals.tokens,
                costUSD: totals.cost,
                rowCount: rows.count,
                projectAttribution: attribution
            )
        }

        struct ProjectAccumulator {
            var tokens: Int64 = 0
            var cost = 0.0
            var rows = 0
            var sources = Set<String>()
            var worktrees = Set<String>()
        }
        var projectTotals: [String: ProjectAccumulator] = [:]
        for row in rows {
            guard sourcesByID[row.sourceID]?.agent.lowercased() == "claude",
                  let project = normalizedProject(row.project)
            else { continue }
            let resolution = projectCatalog.resolve(project)
            var total = projectTotals[resolution.canonicalProject] ?? ProjectAccumulator()
            let (tokens, overflow) = total.tokens.addingReportingOverflow(row.totalTokens)
            guard !overflow else { continue }
            let cost = total.cost + row.costUSD
            guard cost.isFinite else { continue }
            total.tokens = tokens
            total.cost = cost
            total.rows += 1
            total.sources.insert(row.sourceID)
            if let worktree = resolution.worktree { total.worktrees.insert(worktree) }
            projectTotals[resolution.canonicalProject] = total
        }

        let projects = projectTotals.map { name, total in
            MachineUsageProjectSummary(
                name: name,
                totalTokens: total.tokens,
                costUSD: total.cost,
                rowCount: total.rows,
                sourceCount: total.sources.count,
                worktrees: total.worktrees.sorted()
            )
        }
        let totals = sum(rows)
        let attributedRows = rows.filter { row in
            sourcesByID[row.sourceID]?.agent.lowercased() == "claude"
                && normalizedProject(row.project) != nil
        }.count
        let unsupported = sourceSummaries.filter { $0.projectAttribution == .unavailable }.count
        let scopedSnapshot = MachineUsageSnapshot(
            generatedAt: snapshot.generatedAt,
            sources: scopedSources,
            rows: rows
        )
        let machines = MachineUsageAggregator.summaries(
            snapshot: scopedSnapshot,
            period: period,
            now: now
        ).filter { summary in
            scopedSources.contains { $0.machine == summary.machine.rawValue }
        }

        return MachineUsageBreakdown(
            totalTokens: totals.tokens,
            costUSD: totals.cost,
            rowCount: rows.count,
            attributedRowCount: attributedRows,
            sourceCount: scopedSources.count,
            unsupportedSourceCount: unsupported,
            machines: machines,
            sources: sourceSummaries,
            projects: projects
        )
    }

    private static func normalizedProject(_ project: String?) -> String? {
        project?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }

    private static func sum(_ rows: [MachineUsageRow]) -> (tokens: Int64, cost: Double) {
        var tokens: Int64 = 0
        var cost = 0.0
        for row in rows {
            let (nextTokens, overflow) = tokens.addingReportingOverflow(row.totalTokens)
            guard !overflow else { continue }
            let nextCost = cost + row.costUSD
            guard nextCost.isFinite else { continue }
            tokens = nextTokens
            cost = nextCost
        }
        return (tokens, cost)
    }
}
