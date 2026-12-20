//
//  SnapshotHelper.swift
//  TurnoClaseProfesorUITests
//
//  Helper de capturas de pantalla para Fastlane. Activa el modo demo
//  explícito con el argumento de lanzamiento `-demoMode` (datos de
//  muestra, sin red ni emuladores) y guarda cada captura como
//  adjunto permanente del test.
//

import XCTest

/// Configura la app para la sesión de capturas: modo demo explícito.
func setupSnapshot(_ app: XCUIApplication) {
    app.launchArguments = ["-demoMode"]
}

/// Guarda una captura con el nombre indicado (p. ej. "01-PantallaLogin").
func snapshot(_ name: String) {
    let screenshot = XCUIApplication().screenshot()
    XCTContext.runActivity(named: name) { activity in
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        activity.add(attachment)
    }
}
