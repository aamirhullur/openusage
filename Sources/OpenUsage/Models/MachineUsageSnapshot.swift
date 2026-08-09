import Foundation

struct MachineUsageSnapshot: Codable, Equatable, Sendable {
    var generatedAt: Date
    var sources: [MachineUsageSource]
    var rows: [MachineUsageRow]

    private enum CodingKeys: String, CodingKey {
        case generatedAt = "generated_at"
        case sources
        case rows
    }

    init(generatedAt: Date, sources: [MachineUsageSource], rows: [MachineUsageRow]) {
        self.generatedAt = generatedAt
        self.sources = sources
        self.rows = rows
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let rawGeneratedAt = try values.decode(String.self, forKey: .generatedAt)
        guard let generatedAt = OpenUsageISO8601.date(from: rawGeneratedAt) else {
            throw DecodingError.dataCorruptedError(
                forKey: .generatedAt,
                in: values,
                debugDescription: "Invalid snapshot timestamp."
            )
        }
        self.generatedAt = generatedAt
        self.sources = try values.decode([MachineUsageSource].self, forKey: .sources)
        self.rows = try values.decode([MachineUsageRow].self, forKey: .rows)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(OpenUsageISO8601.string(from: generatedAt), forKey: .generatedAt)
        try values.encode(sources, forKey: .sources)
        try values.encode(rows, forKey: .rows)
    }
}

struct MachineUsageSource: Codable, Equatable, Sendable {
    var id: String
    var machine: String
    var account: String
    var agent: String
    /// `nil` means the collector is known but has not completed its first sync yet.
    /// A malformed non-null timestamp still rejects the source and, therefore, the snapshot.
    var lastSyncAt: Date?

    private enum CodingKeys: String, CodingKey {
        case id, machine, account, agent
        case lastSyncAt = "last_sync_at"
    }

    init(id: String, machine: String, account: String, agent: String, lastSyncAt: Date?) {
        self.id = id
        self.machine = machine
        self.account = account
        self.agent = agent
        self.lastSyncAt = lastSyncAt
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        machine = try values.decode(String.self, forKey: .machine)
        account = try values.decode(String.self, forKey: .account)
        agent = try values.decode(String.self, forKey: .agent)
        if let rawLastSyncAt = try values.decodeIfPresent(String.self, forKey: .lastSyncAt) {
            guard let lastSyncAt = OpenUsageISO8601.date(from: rawLastSyncAt) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .lastSyncAt,
                    in: values,
                    debugDescription: "Invalid source timestamp."
                )
            }
            self.lastSyncAt = lastSyncAt
        } else {
            self.lastSyncAt = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(machine, forKey: .machine)
        try values.encode(account, forKey: .account)
        try values.encode(agent, forKey: .agent)
        try values.encode(lastSyncAt.map(OpenUsageISO8601.string), forKey: .lastSyncAt)
    }
}

struct MachineUsageRow: Codable, Equatable, Sendable {
    var sourceID: String
    var date: String
    var model: String
    var project: String?
    var inputTokens: Int64
    var outputTokens: Int64
    var cacheCreationTokens: Int64
    var cacheReadTokens: Int64
    var totalTokens: Int64
    var costUSD: Double

    private enum CodingKeys: String, CodingKey {
        case sourceID = "source_id"
        case date, model, project
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cacheCreationTokens = "cache_creation_tokens"
        case cacheReadTokens = "cache_read_tokens"
        case totalTokens = "total_tokens"
        case costUSD = "cost_usd"
    }

    init(
        sourceID: String,
        date: String,
        model: String,
        project: String?,
        inputTokens: Int64,
        outputTokens: Int64,
        cacheCreationTokens: Int64,
        cacheReadTokens: Int64,
        totalTokens: Int64,
        costUSD: Double
    ) {
        self.sourceID = sourceID
        self.date = date
        self.model = model
        self.project = project
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheCreationTokens = cacheCreationTokens
        self.cacheReadTokens = cacheReadTokens
        self.totalTokens = totalTokens
        self.costUSD = costUSD
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        sourceID = try values.decode(String.self, forKey: .sourceID)
        date = try values.decode(String.self, forKey: .date)
        model = try values.decode(String.self, forKey: .model)
        project = try values.decodeIfPresent(String.self, forKey: .project)
        inputTokens = try values.decode(Int64.self, forKey: .inputTokens)
        outputTokens = try values.decode(Int64.self, forKey: .outputTokens)
        cacheCreationTokens = try values.decode(Int64.self, forKey: .cacheCreationTokens)
        cacheReadTokens = try values.decode(Int64.self, forKey: .cacheReadTokens)
        totalTokens = try values.decode(Int64.self, forKey: .totalTokens)
        costUSD = try values.decode(Double.self, forKey: .costUSD)

        let tokenValues = [inputTokens, outputTokens, cacheCreationTokens, cacheReadTokens, totalTokens]
        guard !sourceID.isEmpty,
              MachineUsageDay.date(from: date) != nil,
              tokenValues.allSatisfy({ $0 >= 0 }),
              costUSD.isFinite,
              costUSD >= 0
        else {
            throw DecodingError.dataCorruptedError(
                forKey: .totalTokens,
                in: values,
                debugDescription: "Invalid usage row."
            )
        }
    }
}

enum MachineUsageCodec {
    static func decode(_ data: Data) throws -> MachineUsageSnapshot {
        try JSONDecoder().decode(MachineUsageSnapshot.self, from: data)
    }
}
