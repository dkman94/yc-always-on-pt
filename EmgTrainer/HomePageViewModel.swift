import Foundation
import Combine

class HomePageViewModel: ObservableObject {
    @Published var connectedDevices: [String] = []
    @Published var previouslyConnectedDevices: [String] = ["EMG Device 1", "EMG Device 2"]
    
    func startTraining() {
        // Implement training start logic
    }
    
    func pairAndConnect() {
        // Implement pairing and connection logic
        // For demo, move a device from previouslyConnectedDevices to connectedDevices
        if let device = previouslyConnectedDevices.first {
            connectedDevices.append(device)
            previouslyConnectedDevices.removeFirst()
        }
    }
    
    func addDevice() {
        // Implement add device logic
        // For demo, add a new device
        let newDevice = "EMG Device " + String(connectedDevices.count + previouslyConnectedDevices.count + 1)
        previouslyConnectedDevices.append(newDevice)
    }
}
