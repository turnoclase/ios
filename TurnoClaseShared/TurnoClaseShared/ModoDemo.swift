//  Copyright 2026 Ion Jaureguialzo Sarasola.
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
//  ModoDemo.swift
//  TurnoClaseShared
//
//  Modo demo/capturas de pantalla (Fastlane): se activa únicamente con el
//  argumento de lanzamiento explícito `-demoMode`. En ese modo las apps
//  muestran datos de muestra (aula BE131, PIN 1234, ...) sin tocar Firebase
//  ni la red. Los tests auténticos contra los emuladores nunca lo activan.

import Foundation

public enum ModoDemo {
    /// `true` cuando la app se lanzó con el argumento `-demoMode`.
    public static var activo: Bool {
        activo(argumentos: ProcessInfo.processInfo.arguments)
    }

    public static func activo(argumentos: [String]) -> Bool {
        argumentos.contains("-demoMode")
    }
}
