//
//  AlumnoFeatureTest.swift
//  TurnoClaseUITests
//
//  Feature test de UI del alumno contra la suite de emuladores de Firebase
//  (Auth 9099 / Firestore 8080 / Functions 5001), nunca contra producción.
//  PRERREQUISITO: emuladores arrancados desde `backend/`:
//  `firebase emulators:start --only auth,firestore,functions`
//

import XCTest

class AlumnoFeatureTest: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    // ID token de la sesión anónima del test. Las reglas del emulador (copias de las de
    // producción) rechazan escrituras sin autenticación.
    private var tokenTest: String = ""
    private var uidTest: String = ""

    @MainActor
    func testFlujoAlumnoPuntaAPunto() async throws {
        // 1. Crear la sesión anónima del test (las reglas del emulador exigen token)
        let sesion = try await sesionAutenticada()
        tokenTest = sesion.token
        uidTest = sesion.uid

        // 2. Lanzar la app contra los emuladores
        let app = XCUIApplication()
        app.launchArguments = ["-useEmulators", "-resetTestState", "-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launch()

        // 3. Usar un aula única para no interferir con otros tests del emulador
        let codigoAula = String(UUID().uuidString.prefix(5))
        try await escribirCodigoAula(app, codigo: codigoAula, timeout: 15)
        _ = try await sembrarAula(codigo: codigoAula)

        // 4. Pulsar "conectar" — la app muestra la pantalla de turno
        let botonConectar = app.descendants(matching: .any).matching(identifier: "botonConectar").firstMatch
        XCTAssertTrue(botonConectar.waitForExistence(timeout: 15), "Botón conectar no apareció")
        botonConectar.tap()

        let botonCodigoAula = app.descendants(matching: .any).matching(identifier: "botonCodigoAula").firstMatch
        XCTAssertTrue(botonCodigoAula.waitForExistence(timeout: 15), "La pantalla de turno no apareció")
        XCTAssertEqual(textoVisible(botonCodigoAula), codigoAula, "El código de aula mostrado no coincide")

        // 5. El alumno queda encolado y la UI muestra que es su turno
        try await esperarCola(codigo: codigoAula, timeout: 30)
        try await esperarTexto(app, identificador: "mensajeEstado", valor: "It's your turn!", timeout: 30)

        // 6. El profesor atiende al alumno (borra la cola) — la app lo detecta
        try await eliminarTodasLasColas(codigo: codigoAula)
        await esperarBotonActualizar(app, timeout: 30)
    }

    // MARK: - REST (emuladores, autenticado)

    /// Firma en la Auth emulator con una cuenta anónima y devuelve el token de ID
    /// y el UID de la sesión (los secretos del emulador no son necesarios).
    private func sesionAutenticada() async throws -> (token: String, uid: String) {
        let url = URL(string: "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signUp?key=dummy")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["returnSecureToken": true])
        let (data, respuesta) = try await URLSession.shared.data(for: request)
        let status = (respuesta as? HTTPURLResponse)?.statusCode ?? -1
        XCTAssertTrue(status == 200, "No se pudo crear la sesión anónima del test (status \(status))")
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let token = json?["idToken"] as? String,
              let uid = json?["localId"] as? String else {
            throw NSError(domain: "AlumnoFeatureTest", code: 1)
        }
        return (token, uid)
    }

    private func urlEmulador(_ ruta: String) -> URL {
        if ruta == ":runQuery" {
            return URL(string: "http://127.0.0.1:8080/v1/projects/turnoclase-eu/databases/(default)/documents:runQuery")!
        }
        return URL(string: "http://127.0.0.1:8080/v1/projects/turnoclase-eu/databases/(default)/documents/\(ruta)")!
    }

    private func autenticado(_ request: inout URLRequest) {
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(tokenTest)", forHTTPHeaderField: "Authorization")
    }

    private func sembrarAula(codigo: String) async throws -> String {
        var request = URLRequest(url: urlEmulador("profesores/\(uidTest)/aulas"))
        request.httpMethod = "POST"
        autenticado(&request)
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "fields": [
                "codigo": ["stringValue": codigo],
                "espera": ["integerValue": "5"],
                "pin": ["stringValue": "1234"],
            ],
        ])
        let (data, respuesta) = try await URLSession.shared.data(for: request)
        let status = (respuesta as? HTTPURLResponse)?.statusCode ?? -1
        XCTAssertTrue(status == 200 || status == 204, "No se pudo sembrar el aula (status \(status))")
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let name = json?["name"] as? String else {
            throw NSError(domain: "AlumnoFeatureTest", code: 1)
        }
        return name
    }

    private func listarAulas(codigo: String) async throws -> [[String: Any]] {
        let body: [String: Any] = [
            "structuredQuery": [
                "from": [["collectionId": "aulas", "allDescendants": true]],
                "where": [
                    "fieldFilter": [
                        "field": ["fieldPath": "codigo"],
                        "op": "EQUAL",
                        "value": ["stringValue": codigo],
                    ],
                ],
            ],
        ]
        var request = URLRequest(url: urlEmulador(":runQuery"))
        request.httpMethod = "POST"
        autenticado(&request)
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await URLSession.shared.data(for: request)
        let json = try JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        return json?.compactMap { ($0["document"] as? [String: Any]) } ?? []
    }

    private func listarCola(rutaAula: String) async throws -> [[String: Any]] {
        let rutaRelativa = rutaAula.replacingOccurrences(of: "projects/turnoclase-eu/databases/(default)/documents/", with: "")
        var request = URLRequest(url: urlEmulador("\(rutaRelativa)/cola"))
        autenticado(&request)
        let (data, _) = try await URLSession.shared.data(for: request)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return json?["documents"] as? [[String: Any]] ?? []
    }

    private func eliminarDocumento(_ rutaCompleja: String) async throws {
        let rutaRelativa = rutaCompleja.replacingOccurrences(of: "projects/turnoclase-eu/databases/(default)/documents/", with: "")
        var request = URLRequest(url: urlEmulador(rutaRelativa))
        request.httpMethod = "DELETE"
        autenticado(&request)
        _ = try await URLSession.shared.data(for: request)
    }

    // MARK: - Helpers

    private func escribirCodigoAula(_ app: XCUIApplication, codigo: String, timeout: TimeInterval) async throws {
        let campo = app.descendants(matching: .any).matching(identifier: "campoAula").firstMatch
        guard campo.waitForExistence(timeout: timeout) else {
            throw NSError(domain: "AlumnoFeatureTest", code: 2)
        }
        campo.tap()
        if let valor = campo.value as? String, !valor.isEmpty {
            campo.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: valor.count))
        }
        campo.typeText(codigo)
        XCTAssertEqual(campo.value as? String, codigo)
    }

    private func esperarCola(codigo: String, timeout: TimeInterval) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let aulas = (try? await listarAulas(codigo: codigo)) ?? []
            for aula in aulas {
                if let name = aula["name"] as? String,
                   let docs = try? await listarCola(rutaAula: name), !docs.isEmpty {
                    return
                }
            }
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
        XCTFail("El alumno no quedó encolado en el emulador tras \(timeout) s")
        throw NSError(domain: "AlumnoFeatureTest", code: 3)
    }

    private func esperarTexto(_ app: XCUIApplication, identificador: String, valor: String, timeout: TimeInterval) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let elemento = app.descendants(matching: .any).matching(identifier: identificador).firstMatch
            if let texto = textoVisible(elemento), texto == valor {
                return
            }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        XCTFail("La etiqueta \(identificador) no mostró \(valor) tras \(timeout) s")
        throw NSError(domain: "AlumnoFeatureTest", code: 4)
    }

    private func eliminarTodasLasColas(codigo: String) async throws {
        let aulas = try await listarAulas(codigo: codigo)
        for aula in aulas {
            guard let name = aula["name"] as? String else { continue }
            for doc in (try? await listarCola(rutaAula: name)) ?? [] {
                if let docName = doc["name"] as? String {
                    try await eliminarDocumento(docName)
                }
            }
        }
    }

    private func esperarBotonActualizar(_ app: XCUIApplication, timeout: TimeInterval) async {
        let deadline = Date().addingTimeInterval(timeout)
        let boton = app.descendants(matching: .any).matching(identifier: "botonActualizar").firstMatch
        while Date() < deadline {
            if boton.exists && boton.isEnabled {
                return
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        XCTFail("El botón de actualizar no apareció tras \(timeout) s")
    }

    private func textoVisible(_ elemento: XCUIElement) -> String? {
        if let label = elemento.label as? String, !label.isEmpty { return label }
        if let value = elemento.value as? String, !value.isEmpty { return value }
        return nil
    }
}
