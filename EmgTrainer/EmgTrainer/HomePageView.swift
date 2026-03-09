//
//  ContentView.swift
//  EmgTrainer
//
//  Created by Deepak Kumar on 6/9/25.
//

import SwiftUI

struct HomePageView: View {
    
    @ObservedObject var viewModel: HomePageViewModel = HomePageViewModel()
    @State private var isSharing: Bool = false
    @State private var shareURL: URL? = nil
    @State private var showExportAlert: Bool = false
    @State private var exportMessage: String = ""
    var body: some View {
        VStack(spacing: 16) {
            Text("EMG Trainer")
                .font(.largeTitle)
                .bold()
                .padding(.top)

            // Connected device section
            if let connectedName = viewModel.connectedDeviceName {
                VStack(spacing: 8) {
                    Text("Connected:")
                        .font(.headline)
                    Text(connectedName)
                        .font(.subheadline)

                    if let emg = viewModel.emgLevel {
                        Text("EMG: \(emg)")
                    } else {
                        Text("EMG: --")
                    }

                    if let battery = viewModel.batteryLevel {
                        Text("Battery: \(battery)%")
                    }

                    if let color = viewModel.deviceColorID {
                        Text("Color ID: \(color)")
                    }
                    
                    // IMU live display
                    VStack(alignment: .leading, spacing: 6) {
                        Text("iPhone IMU")
                            .font(.headline)
                        
                        HStack {
                            VStack(alignment: .leading) {
                                Text("Pitch: \(viewModel.latestPitch)")
                                Text("Roll: \(viewModel.latestRoll)")
                                Text("Yaw: \(viewModel.latestYaw)")
                            }
                            Spacer()
                            Text("Samples: \(viewModel.imuBuffer.count)")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        .padding(8)
                        .background(Color(UIColor.systemBackground))
                        .cornerRadius(6)
                    }

                    HStack {
                        Button("Start Training") {
                            viewModel.startTraining()
                        }
                        Button("Disconnect") {
                            viewModel.disconnect()
                        }
                    }

                    // Export buttons
                    HStack(spacing: 12) {
                        Button("Export Now") {
                            Task {
                                await viewModel.exportCurrentRecordingToJSON()
                                await MainActor.run {
                                    if let url = viewModel.lastExportURL {
                                        exportMessage = "Exported to: \(url.lastPathComponent)"
                                        shareURL = url
                                        showExportAlert = true
                                    } else if let err = viewModel.lastExportError {
                                        exportMessage = "Export failed: \(err)"
                                        showExportAlert = true
                                    } else {
                                        exportMessage = "Export finished"
                                        showExportAlert = true
                                    }
                                }
                            }
                        }

                        Button("Export & Share") {
                            Task {
                                await viewModel.exportCurrentRecordingToJSON()
                                await MainActor.run {
                                    if let url = viewModel.lastExportURL {
                                        shareURL = url
                                        isSharing = true
                                    } else if let err = viewModel.lastExportError {
                                        exportMessage = "Export failed: \(err)"
                                        showExportAlert = true
                                    } else {
                                        exportMessage = "Export failed: unknown error"
                                        showExportAlert = true
                                    }
                                }
                            }
                        }
                        .sheet(isPresented: $isSharing, onDismiss: { shareURL = nil }) {
                            if let url = shareURL {
                                ActivityView(activityItems: [url])
                            } else {
                                Text("No file to share")
                            }
                        }
                    }
                }
                .padding()
                .background(Color(UIColor.secondarySystemBackground))
                .cornerRadius(8)
            } else {
                // No active connection
                if viewModel.previouslyConnectedDevices.isEmpty {
                    Text("No devices connected.")
                        .padding()
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No active devices. Previously connected:")
                            .font(.headline)
                        List(viewModel.previouslyConnectedDevices, id: \.self) { device in
                            Text(device)
                        }
                        Button("Pair & Connect") {
                            viewModel.pairAndConnect()
                        }
                    }
                }
            }

            // Discovered peripherals and scan controls
            VStack(spacing: 8) {
                if viewModel.cbManagerIsInitialized {
                    HStack {
                        Button("Start Scan") { viewModel.startScan() }
                        Button("Stop Scan") { viewModel.stopScan() }
                    }
                }
                if !viewModel.discoveredPeripheralNames.isEmpty {
                    Text("Discovered Devices:")
                        .font(.headline)
                    List(Array(zip(viewModel.discoveredPeripheralNames.indices, viewModel.discoveredPeripheralNames)), id: \.0) { index, name in
                        HStack {
                            Text(name)
                            Spacer()
                            Button("Connect") {
                                let peripheral = viewModel.discoveredPeripherals[index]
                                viewModel.connectPeripheral(peripheral)
                            }
                        }
                    }
                    .frame(maxHeight: 200)
                }
            }

            // Analysis response / error section
            if let error = viewModel.analysisError {
                Text("Analysis Error: \(error)")
                    .foregroundColor(.red)
                    .padding()
            }

            if let response = viewModel.analysisResponse {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Analysis Result")
                        .font(.headline)

                    Text(response.message)
                        .font(.subheadline)

                    // Feedback
                    Text("Feedback")
                        .font(.subheadline)
                        .bold()

                    Text("Overall Score: \(String(format: "%.1f", response.feedback.overall_score))/100")
                        .font(.title2)
                        .bold()

                    Text(response.feedback.summary)
                        .font(.body)

                    // Analysis metrics
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Analysis Metrics")
                            .font(.subheadline)
                            .bold()

                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Mean Amplitude: \(String(format: "%.3f", response.analysis.amplitude_mean))")
                                Text("Std Dev: \(String(format: "%.3f", response.analysis.amplitude_std))")
                                Text("Activation %: \(String(format: "%.1f", response.analysis.activation_percentage))%")
                            }
                            Spacer()
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Activations: \(response.analysis.num_activations)")
                                Text("Consistency: \(String(format: "%.1f", response.analysis.consistency_score))")
                                Text("Muscle Engagement: \(String(format: "%.1f", response.analysis.muscle_engagement_score))")
                                Text("Timing Consistency: \(String(format: "%.1f", response.analysis.timing_consistency_score))")
                            }
                        }
                    }

                    // Recommendations
                    if !response.recommendations.isEmpty {
                        Text("Recommendations:")
                            .font(.headline)
                        ForEach(response.recommendations, id: \.self) { rec in
                            Text("• \(rec)")
                                .font(.subheadline)
                        }
                    }
                }
                .padding()
                .background(Color(UIColor.secondarySystemBackground))
                .cornerRadius(8)
            }

            Spacer()

            Button("Add Device") {
                viewModel.addDevice()
            }
            .padding(.bottom)
        }
        .padding()
        .onAppear {
            // Optionally start scanning automatically
            viewModel.bindAndInitializeBluetoothManager()
        }
        .alert(isPresented: $showExportAlert) {
            Alert(title: Text("Export"), message: Text(exportMessage), dismissButton: .default(Text("OK")))
        }
    }
}

// ActivityView wrapper to use UIActivityViewController in SwiftUI
struct ActivityView: UIViewControllerRepresentable {
    let activityItems: [Any]
    let applicationActivities: [UIActivity]? = nil

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: activityItems, applicationActivities: applicationActivities)
        return vc
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {
        // no-op
    }
}

#Preview {
    HomePageView(viewModel: HomePageViewModel())
}
