//
//  SwissSigApp.swift
//  SwissSig
//
//  Created by Firoz Alam on 25/07/26.
//

import SwiftUI

@main
struct SwissSigApp: App {
    @StateObject private var environment = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            HackProbeView()   // TEMP DIAGNOSTIC
                .environmentObject(environment.appState)
                .environmentObject(environment)
                .environmentObject(environment.savedArticlesCache)
        }
    }
}
