//
//  two_cellApp.swift
//  two-cell
//

import SwiftUI

@main
struct two_cellApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}
