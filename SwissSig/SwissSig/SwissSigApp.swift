//
//  SwissSigApp.swift
//  SwissSigc
//  Created by Firoz Alam on 25/07/26.
//

import SwiftUI

@main
struct SwissSigApp: App {
    @StateObject private var environment = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            // AppLaunchView, not AppRootView. It holds the splash over the app until the
            // mark has had time to turn and the stored session has been checked, then hands
            // over to AppRootView underneath. It was written for exactly that and then never
            // wired up here, so the animation simply never played.
            AppLaunchView()
                .environmentObject(environment.appState)
                .environmentObject(environment)
                .environmentObject(environment.savedArticlesCache)
        }
    }
}
