//
//  MacLoginView.swift
//  cascade
//
//  Created by Thomas Rife on 12/9/26.
//

import SwiftUI
import Foundation

struct MacLoginView: View {
    @State private var username = ""
    @State private var password = ""
    @State private var isSigningIn = false
    @State private var errorMessage: String?
    
    @EnvironmentObject private var sessionStore: SessionStore

    var body: some View {
        VStack {
            Text("hello world")
        }
    }
}

#Preview {
    MacLoginView()
        .environmentObject(SessionStore())
}
