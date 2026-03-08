import SwiftUI

struct HomePageView: View {
    @ObservedObject var viewModel: HomePageViewModel
    
    var body: some View {
        VStack(spacing: 24) {
            Text("EMG Trainer")
                .font(.largeTitle)
                .bold()
                .padding(.top)
            
            if viewModel.connectedDevices.isEmpty {
                if viewModel.previouslyConnectedDevices.isEmpty {
                    Text("No devices connected.")
                } else {
                    Text("No active devices. Previously connected:")
                    List(viewModel.previouslyConnectedDevices, id: \ .self) { device in
                        Text(device)
                    }
                    Button("Pair & Connect") {
                        viewModel.pairAndConnect()
                    }
                }
            } else {
                Text("Connected Devices:")
                List(viewModel.connectedDevices, id: \ .self) { device in
                    Text(device)
                }
                Button("Start Training") {
                    viewModel.startTraining()
                }
            }
            
            Spacer()
            Button("Add Device") {
                viewModel.addDevice()
            }
            .padding(.bottom)
        }
        .padding()
    }
}

#Preview {
    HomePageView(viewModel: HomePageViewModel())
}
