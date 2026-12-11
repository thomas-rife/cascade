//
//  MacServerConnectView.swift
//  cascade
//
//  Created by Thomas Rife on 12/9/26.
//

import SwiftUI

struct MacServerConnectView: View {
    @State private var serverURL = ""
    @State private var isConnecting = false
    @State private var errorMessage: String?
    
    @EnvironmentObject private var sessionStore: SessionStore
    
    var body: some View {
    }
}
