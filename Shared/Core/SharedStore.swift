import Foundation

/// App Group–backed persistence shared between the app and its Screen Time
/// extensions. Values are stored under separate keys so that the processes
/// that own them (app → config, extensions → lock state/history) rarely contend.
final class SharedStore {
    static let shared = SharedStore()

    private enum Key {
        static let config = "locked.config.v1"
        static let lockState = "locked.lockState.v1"
        static let history = "locked.history.v1"
        static let deviceId = "locked.deviceId"
    }

    let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let lock = NSRecursiveLock() // re-entrant: lock-state updates may touch config

    private init() {
        defaults = UserDefaults(suiteName: AppConfig.appGroup) ?? .standard
    }

    // MARK: Config

    var config: LockedConfig {
        get { read(Key.config) ?? LockedConfig() }
        set { write(newValue, Key.config) }
    }

    func updateConfig(_ mutate: (inout LockedConfig) -> Void) {
        lock.lock(); defer { lock.unlock() }
        var c = config
        mutate(&c)
        config = c
    }

    // MARK: Lock state

    var lockState: LockState {
        get { read(Key.lockState) ?? LockState() }
        set { write(newValue, Key.lockState) }
    }

    func updateLockState(_ mutate: (inout LockState) -> Void) {
        lock.lock(); defer { lock.unlock() }
        var s = lockState
        mutate(&s)
        lockState = s
    }

    // MARK: History

    var history: [LockoutRecord] {
        get { read(Key.history) ?? [] }
        set { write(Array(newValue.prefix(500)), Key.history) }
    }

    func appendHistory(_ record: LockoutRecord) {
        lock.lock(); defer { lock.unlock() }
        var h = history.filter { $0.id != record.id }
        h.insert(record, at: 0)
        history = h
    }

    func markSynced(_ ids: Set<UUID>) {
        lock.lock(); defer { lock.unlock() }
        history = history.map { var r = $0; if ids.contains(r.id) { r.synced = true }; return r }
    }

    // MARK: Device identity

    var deviceId: String {
        if let id = defaults.string(forKey: Key.deviceId) { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: Key.deviceId)
        return id
    }

    func resetAll() {
        [Key.config, Key.lockState, Key.history].forEach { defaults.removeObject(forKey: $0) }
    }

    // MARK: Coding

    private func read<T: Decodable>(_ key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? decoder.decode(T.self, from: data)
    }

    private func write<T: Encodable>(_ value: T, _ key: String) {
        guard let data = try? encoder.encode(value) else { return }
        defaults.set(data, forKey: key)
    }
}
