//
//  ClippApp.swift
//  Clipp
//
//  Created by Marton Anka on 5/23/26.
//

import SwiftUI

@main
struct ClippApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if DemoMode.showsWidget, #available(iOS 17.0, *) {
                DemoWidgetGallery()
            } else if DemoMode.showsKeyboard, #available(iOS 17.0, *) {
                DemoKeyboardGallery()
            } else {
                ContentView()
            }
            #else
            ContentView()
            #endif
        }
    }
}
