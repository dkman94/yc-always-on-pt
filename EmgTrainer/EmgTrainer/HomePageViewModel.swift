import Foundation
import Combine
import CoreBluetooth
import CoreMotion

struct EMGAnalysisRequest: Codable {
    let emgSignal: [Double]
    let samplingRate: Int
    let activityType: String
    let userId: String?
    let sessionId: String?
    let imuSamples: [IMUSample]?

    enum CodingKeys: String, CodingKey {
        case emgSignal = "emg_signal"
        case samplingRate = "sampling_rate"
        case activityType = "activity_type"
        case userId = "user_id"
        case sessionId = "session_id"
        case imuSamples = "imu_samples"
    }
}

struct IMUSample: Codable {
    let timestamp: TimeInterval
    let pitch: Double
    let roll: Double
    let yaw: Double
}

struct EMGAnalysisResponse: Codable {
    let success: Bool
    let message: String
    let analysis: Analysis
    let feedback: Feedback
    let recommendations: [String]
}

struct Analysis: Codable {
    let amplitude_mean: Double
    let amplitude_std: Double
    let activation_percentage: Double
    let num_activations: Int
    let consistency_score: Double
    let muscle_engagement_score: Double
    let timing_consistency_score: Double
}

struct Feedback: Codable {
    let overall_score: Double
    let consistency: SubFeedback
    let muscle_activation: MuscleActivation
    let timing: SubFeedback
    let summary: String
}

struct SubFeedback: Codable {
    let score: Double
    let status: String
    let message: String
}

struct MuscleActivation: Codable {
    let score: Double
    let status: String
    let percentage: Double
    let message: String
}

// Recording export model
struct RecordingExport: Codable {
    let recordedAt: TimeInterval
    let duration: TimeInterval
    let emgSignal: [Double]
    let samplingRate: Int
    let imuSamples: [IMUSample]
}

class HomePageViewModel: ObservableObject {
    // Published UI state
    @Published var cbManagerIsInitialized: Bool = false
    @Published var discoveredPeripherals: [CBPeripheral] = []
    @Published var discoveredPeripheralNames: [String] = []
    @Published var connectedPeripheral: CBPeripheral?
    @Published var connectedDeviceName: String? = nil

    @Published var emgLevel: Int?
    @Published var batteryLevel: Int?
    @Published var deviceColorID: UInt8?

    @Published var previouslyConnectedDevices: [String] = []

    // EMG collection / analysis
    @Published private(set) var emgBuffer: [Double] = []
    @Published var isCollecting: Bool = false
    @Published var analysisResponse: EMGAnalysisResponse? = nil
    @Published var analysisError: String? = nil

    // IMU from iPhone
    @Published private(set) var imuBuffer: [IMUSample] = []
    @Published var latestPitch: Double?
    @Published var latestRoll: Double?
    @Published var latestYaw: Double?

    // periodic analysis configuration
    @Published var analysisInterval: TimeInterval = 5.0
    @Published var samplingRate: Int = 10

    // Recording/export configuration
    @Published var recordingDuration: TimeInterval = 20.0 // default used if start time unavailable
    @Published var recordingStartTime: TimeInterval? = nil
    @Published var lastExportURL: URL? = nil
    @Published var lastExportError: String? = nil

    private var cancellables = Set<AnyCancellable>()
    private var analysisTimerCancellable: AnyCancellable? = nil
    private var isSendingAnalysis: Bool = false

    private let bt = BluetoothManager.shared

    // CoreMotion
    private let motion = CMMotionManager()
    private let motionQueue = OperationQueue()

    func bindAndInitializeBluetoothManager() {
        bindBluetoothManager()
        bt.initializeCentralManager()
    }

    private func bindBluetoothManager() {
        bt.$cbManagerIsInitialized
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isInitialized in
                guard let self = self else { return }
                self.cbManagerIsInitialized = isInitialized
                if isInitialized {
                    print("Bluetooth Manager initialized.")
                }
            }
            .store(in: &cancellables)

        bt.$discoveredPeripherals
            .receive(on: DispatchQueue.main)
            .sink { [weak self] peripherals in
                guard let self = self else { return }
                self.discoveredPeripherals = peripherals
                self.discoveredPeripheralNames = peripherals.map { $0.name ?? $0.identifier.uuidString }
            }
            .store(in: &cancellables)

        bt.$connectedPeripheral
            .receive(on: DispatchQueue.main)
            .sink { [weak self] peripheral in
                guard let self = self else { return }
                self.connectedPeripheral = peripheral
                self.connectedDeviceName = peripheral?.name ?? peripheral?.identifier.uuidString
                if let name = self.connectedDeviceName, let index = self.previouslyConnectedDevices.firstIndex(of: name) {
                    self.previouslyConnectedDevices.remove(at: index)
                }
            }
            .store(in: &cancellables)

        bt.$emgLevel
            .receive(on: DispatchQueue.main)
            .assign(to: \.emgLevel, on: self)
            .store(in: &cancellables)

        bt.$batteryLevel
            .receive(on: DispatchQueue.main)
            .assign(to: \.batteryLevel, on: self)
            .store(in: &cancellables)

        bt.$deviceColorID
            .receive(on: DispatchQueue.main)
            .assign(to: \.deviceColorID, on: self)
            .store(in: &cancellables)

        // Collect EMG samples from Bluetooth manager
        bt.$emgLevel
            .compactMap { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in
                guard let self = self else { return }
                if self.isCollecting {
                    self.emgBuffer.append(Double(value))
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - Actions for the View

    func startScan() {
        bt.startScanning()
    }

    func stopScan() {
        bt.stopScanning()
    }

    func connectPeripheral(_ peripheral: CBPeripheral) {
        bt.connect(peripheral)
    }

    func disconnect() {
        bt.disconnect()
    }

    func startTraining(recording: Bool = true) {
        guard connectedPeripheral != nil else { return }
        startCollecting()
        analysisTimerCancellable?.cancel()

        // schedule periodic analysis as before
        analysisTimerCancellable = Timer.publish(every: analysisInterval, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self = self else { return }
                guard self.connectedPeripheral != nil else {
                    self.stopTraining()
                    return
                }
                if self.isSendingAnalysis { return }
                self.isSendingAnalysis = true

                Task {
                    if (self.emgBuffer.count > 10) {
                        await self.sendCollectedSignal(activityType: "walking", samplingRate: self.samplingRate)
                        self.isSendingAnalysis = false
                    }
                }
            }

        // NOTE: removed automatic one-shot export scheduling so recording can be indefinite.
    }

    func stopTraining() {
        analysisTimerCancellable?.cancel()
        analysisTimerCancellable = nil
        isSendingAnalysis = false
        stopCollecting()
    }

    func pairAndConnect() {
        if let name = previouslyConnectedDevices.first {
            if let peripheral = discoveredPeripherals.first(where: { ($0.name ?? $0.identifier.uuidString) == name }) {
                connectPeripheral(peripheral)
                previouslyConnectedDevices.removeFirst()
                return
            }
        }
    }

    func addDevice() {
        let newDevice = "EMG Device " + String((previouslyConnectedDevices.count + discoveredPeripherals.count) + 1)
        previouslyConnectedDevices.append(newDevice)
    }

    func writeDeviceColor(id: UInt8) {
        bt.writeDeviceColor(id: id)
    }

    func readBatteryLevel() {
        bt.readBatteryLevel()
    }

    // MARK: - EMG collection control

    func startCollecting() {
        DispatchQueue.main.async {
            self.emgBuffer.removeAll(keepingCapacity: true)
            self.imuBuffer.removeAll(keepingCapacity: true)
            self.isCollecting = true
            self.recordingStartTime = Date().timeIntervalSince1970
            self.startDeviceMotionUpdates()
        }
    }

    func stopCollecting() {
        DispatchQueue.main.async {
            self.isCollecting = false
            self.stopDeviceMotionUpdates()
            // keep recordingStartTime until export; clearing would lose start metadata
        }
    }

    // MARK: - Device motion (iPhone IMU)

    private func startDeviceMotionUpdates() {
        guard motion.isDeviceMotionAvailable else {
            print("Device motion not available")
            return
        }
        motion.deviceMotionUpdateInterval = 1.0 / max(1.0, Double(samplingRate))
        motion.startDeviceMotionUpdates(to: motionQueue) { [weak self] motionData, error in
            guard let self = self, let dm = motionData, error == nil else { return }

            // Attitude values are in radians. Convert to degrees for convenience.
            let pitchDeg = dm.attitude.pitch * 180.0 / .pi
            let rollDeg = dm.attitude.roll * 180.0 / .pi
            let yawDeg = dm.attitude.yaw * 180.0 / .pi
            let ts = Date().timeIntervalSince1970

            DispatchQueue.main.async {
                self.latestPitch = pitchDeg
                self.latestRoll = rollDeg
                self.latestYaw = yawDeg

                if self.isCollecting {
                    let sample = IMUSample(timestamp: ts, pitch: pitchDeg, roll: rollDeg, yaw: yawDeg)
                    self.imuBuffer.append(sample)
                }
            }
        }
    }

    private func stopDeviceMotionUpdates() {
        if motion.isDeviceMotionActive {
            motion.stopDeviceMotionUpdates()
        }
    }

    deinit {
        stopDeviceMotionUpdates()
    }

    // Send collected EMG buffer to server; updates analysisResponse/analysisError
    func sendCollectedSignal(activityType: String, samplingRate: Int, serverURL: String = "http://192.168.0.3:8000") async {
        // snapshot buffers on main actor
        let emgSnapshot = await MainActor.run { self.emgBuffer }
        let imuSnapshot = await MainActor.run { self.imuBuffer }

        guard !emgSnapshot.isEmpty else { return }

        do {
            let response = try await analyzeEMG(emgSignal: emgSnapshot, samplingRate: samplingRate, activityType: activityType, imuSamples: imuSnapshot, serverURL: serverURL)
            await MainActor.run {
                self.analysisResponse = response
                self.analysisError = nil
                self.emgBuffer.removeAll(keepingCapacity: true)
                self.imuBuffer.removeAll(keepingCapacity: true)
            }
        } catch {
            await MainActor.run {
                self.analysisResponse = nil
                self.analysisError = error.localizedDescription
            }
        }
    }

    // Export current recording buffers to a JSON file in Documents
    func exportCurrentRecordingToJSON(fileNamePrefix: String = "emg_recording") async {
        // snapshot buffers on main actor
        let emgSnapshot = await MainActor.run { self.emgBuffer }
        let imuSnapshot = await MainActor.run { self.imuBuffer }

        // compute duration based on recordingStartTime if available, otherwise fallback
        let now = Date().timeIntervalSince1970
        let durationComputed: TimeInterval
        let startOpt = await MainActor.run { self.recordingStartTime }
        if let start = startOpt {
            durationComputed = max(0, now - start)
        } else if !emgSnapshot.isEmpty && samplingRate > 0 {
            durationComputed = Double(emgSnapshot.count) / Double(samplingRate)
        } else {
            durationComputed = recordingDuration
        }

        guard !emgSnapshot.isEmpty || !imuSnapshot.isEmpty else {
            await MainActor.run {
                self.lastExportError = "No data to export"
            }
            return
        }

        let export = RecordingExport(recordedAt: Date().timeIntervalSince1970,
                                     duration: durationComputed,
                                     emgSignal: emgSnapshot,
                                     samplingRate: samplingRate,
                                     imuSamples: imuSnapshot)
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted]
            let data = try encoder.encode(export)

            let fm = FileManager.default
            let docs = try fm.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let timestamp = Int(Date().timeIntervalSince1970)
            let fileURL = docs.appendingPathComponent("\(fileNamePrefix)_\(timestamp).json")

            try data.write(to: fileURL, options: .atomic)

            await MainActor.run {
                self.lastExportURL = fileURL
                self.lastExportError = nil
                // Optionally clear buffers after export
                self.emgBuffer.removeAll(keepingCapacity: true)
                self.imuBuffer.removeAll(keepingCapacity: true)
                // reset recording start time
                self.recordingStartTime = nil
            }
        } catch {
            await MainActor.run {
                self.lastExportError = error.localizedDescription
                self.lastExportURL = nil
            }
        }
    }

    // MARK: - Networking

    func analyzeEMG(emgSignal: [Double],
                    samplingRate: Int,
                    activityType: String,
                    imuSamples: [IMUSample]? = nil,
                    serverURL: String = "http://192.168.0.3:8000") async throws -> EMGAnalysisResponse {

        guard let url = URL(string: "\(serverURL)/api/v1/analyze-emg") else {
            throw NSError(domain: "Invalid URL", code: -1)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body = EMGAnalysisRequest(
            emgSignal: emgSignal,
            samplingRate: samplingRate,
            activityType: activityType,
            userId: nil,
            sessionId: nil,
            imuSamples: imuSamples
        )

        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              (200...299).contains(httpResponse.statusCode) else {
            throw NSError(domain: "HTTP Error", code: (response as? HTTPURLResponse)?.statusCode ?? -1)
        }

        let decoder = JSONDecoder()
        let decoded = try decoder.decode(EMGAnalysisResponse.self, from: data)
        return decoded
    }
}
