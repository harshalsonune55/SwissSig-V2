import SwiftUI

/// TEMPORARY diagnostic harness — delete before shipping.
struct HackProbeView: View {
    @StateObject private var viewModel = HackathonsViewModel()
    @State private var ready = false

    var body: some View {
        Group {
            if ready { HackathonsView(viewModel: viewModel) } else { Color.black }
        }
        .task {
            var request = URLRequest(url: URL(string: "https://16-171-151-48.sslip.io/api/hackathons?page=1&pageSize=15")!)
            request.setValue("Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiJlNjU3M2E5Yy0zYWE2LTQwYmItYTkyYi0zYjRmY2Q0NWI1YjIiLCJlbWFpbCI6ImRlY2stdG1wQGV4YW1wbGUuY29tIiwiaWF0IjoxNzg2MTE1MTg3LCJleHAiOjE3ODY3MTk5ODd9.chAncze8N4eCNG2wVWdrgjdzFtjO2eRUB2w4D5QxaBI", forHTTPHeaderField: "Authorization")
            if let (data, _) = try? await URLSession.shared.data(for: request),
               let decoded = try? JSONDecoder().decode(HackathonListResponseDTO.self, from: data) {
                viewModel.seed(decoded.hackathons)
            }
            ready = true
        }
    }
}
