//
//  Copyright 2015 Ion Jaureguialzo Sarasola.
//
//  Licensed under the Apache License, Version 2.0 (the "License");
//  you may not use this file except in compliance with the License.
//  You may obtain a copy of the License at
//
//      http://www.apache.org/licenses/LICENSE-2.0
//
//  Unless required by applicable law or agreed to in writing, software
//  distributed under the License is distributed on an "AS IS" BASIS,
//  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//  See the License for the specific language governing permissions and
//  limitations under the License.
//
//
//  AppDelegate.swift
//  TurnoClaseProfesor
//
//  Created by widemos on 19/6/15.
//

import SwiftUI
import UIKit

import XCGLogger

import Firebase
import FirebaseAuth
import FirebaseAppCheck
import FirebaseFirestore
import FirebaseFunctions

/// Los tests auténticos lanzan la app con el argumento `-useEmulators`
/// para apuntar a la suite local (Auth 9099, Firestore 8080, Functions
/// 5001). Sin el argumento se usa producción.
func usarEmuladores(argumentos: [String], enTests: Bool) -> Bool {
    argumentos.contains("-useEmulators") || enTests
}

private final class EmuladorAppCheckProviderFactory: NSObject, AppCheckProviderFactory {
    func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
        EmuladorAppCheckProvider()
    }
}

private final class EmuladorAppCheckProvider: NSObject, AppCheckProvider {
    func getToken(completion handler: @escaping (AppCheckToken?, Error?) -> Void) {
        handler(AppCheckToken(token: "emulator", expirationDate: Date().addingTimeInterval(3600)), nil)
    }
}

// Servicio de logs XCGLogger
let log = XCGLogger.default

// Conexión a Firestore
let db = Firestore.firestore()

// Detectar el estado de la conexión de red
import Reachability

let reachability = try! Reachability()

class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Configurar XCGLogger
        log.setup(level: .debug, showThreadName: true, showLevel: true, showFileNames: true, showLineNumbers: true, writeToFile: "/tmp/app-log.txt", fileLevel: .debug)

        #if DEBUG
        if usarEmuladores(argumentos: ProcessInfo.processInfo.arguments, enTests: NSClassFromString("XCTestCase") != nil) {
            AppCheck.setAppCheckProviderFactory(EmuladorAppCheckProviderFactory())
        } else {
            AppCheck.setAppCheckProviderFactory(AppCheckDebugProviderFactory())
        }
        #endif

        // Habilitar Firebase
        FirebaseApp.configure()

        // REF: Aviso de "missing Push Entitlement" al enviar a la App Store por incluir Firebase: https://stackoverflow.com/a/46802075/5136913

        // Opciones de Firestore
        let settings = FirestoreSettings()

        // Use memory-only cache
        settings.cacheSettings = MemoryCacheSettings(garbageCollectorSettings: MemoryLRUGCSettings())

        #if DEBUG
        if usarEmuladores(argumentos: ProcessInfo.processInfo.arguments, enTests: NSClassFromString("XCTestCase") != nil) {
            Auth.auth().useEmulator(withHost: "127.0.0.1", port: 9099)
            Functions.functions(region: "europe-west1").useEmulator(withHost: "127.0.0.1", port: 5001)
            if ProcessInfo.processInfo.arguments.contains("-resetTestState") {
                try? Auth.auth().signOut()
                if let bundleId = Bundle.main.bundleIdentifier {
                    UserDefaults.standard.removePersistentDomain(forName: bundleId)
                }
            }
            settings.host = "127.0.0.1:8080"
            settings.isSSLEnabled = false
        }
        #endif

        db.settings = settings
        log.info("host=\(db.settings.host) ssl=\(db.settings.isSSLEnabled) args=\(ProcessInfo.processInfo.arguments.joined(separator: " "))")

        // Valor por defecto para el sonido
        UserDefaults.standard.register(defaults: [
            "QUEUE_NOT_EMPTY_SOUND": true
        ])

        return true
    }

    // Pre-calentar tokens de Auth y App Check cada vez que la app pasa a primer plano,
    // antes de que el usuario interactúe. Así el refresco está listo cuando se conecte.
    // En modo emuladores o demo no se toca App Check (la app nunca sale a la red real).
    func applicationDidBecomeActive(_ application: UIApplication) {
        let args = ProcessInfo.processInfo.arguments
        if usarEmuladores(argumentos: args, enTests: NSClassFromString("XCTestCase") != nil) || args.contains("-demoMode") {
            return
        }
        Task.detached(priority: .background) {
              // Tras días de inactividad el ID token de Auth y el token de App
              // Check suelen estar caducados. Usamos forcingRefresh para que el
              // refresco llegue al servidor y esté listo cuando se conecte.
            if let user = Auth.auth().currentUser {
                  _ = try? await user.getIDTokenResult(forcingRefresh: true)
               }
              _ = try? await AppCheck.appCheck().token(forcingRefresh: true)
            }
        }
}
