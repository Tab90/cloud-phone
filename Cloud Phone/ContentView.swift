//
//  ContentView.swift
//  Cloud Phone
//

import SwiftUI

struct ContentView: View {
    @StateObject private var controller = ServerController()

    var body: some View {
        DashboardView()
            .environmentObject(controller)
            .preferredColorScheme(.dark)
    }
}

#Preview {
    ContentView()
}
