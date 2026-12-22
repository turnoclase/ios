//
//  ProfesorFeatureTest.swift
//  TurnoClaseProfesorUITests
//
//  Feature test de UI del profesor contra la suite de emuladores de Firebase
//  (Auth 9099 / Firestore 8080 / Functions 5001), nunca contra producción.
//  PRERREQUISITO: emuladores arrancados desde `backend/`:
//  `firebase emulators:start --only auth,firestore,functions`
//

import XCTest

class ProfesorFeatureTest: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    // ID token de la sesión anónima del test. Las reglas del emulador (copias de las de
    // producción) exigen un token de autenticación válido para leer/escribir.
    private var tokenTest: String = ""
    private var uidTest: String = ""

    @MainActor
    func testFlujoProfesorPuntaAPunto() async throws {
        // 1. Crear la sesión anónima del test (las reglas del emulador rechazan
        //    escrituras sin autenticación).
        let sesion = try await sesionAutenticada()
        tokenTest = sesion.token
        uidTest = sesion.uid

        // 2. Lanzar la app contra los emuladores, con estado de persistencia limpio
        let app = XCUIApplication()
        app.launchArguments = ["-useEmulators", "-resetTestState", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()

        // 3. La app crea el aula vía Functions: el botón de código muestra un código de 5 letras
        let codigoAula = try await esperarCodigoAula(app, timeout: 30)
        XCTAssertEqual(codigoAula.count, 5, "La app no creó un aula con código de 5 letras")

        // 4. Buscar la aula creada y sembrar alumno + cola (autenticado)
        let rutaAula = try await buscarAulaPorCodigo(codigoAula)
        try await sembrarAlumno(uidTest: uidTest, nombre: "Ana")
        try await sembrarCola(rutaAula: rutaAula, alumno: uidTest)

        // 5. La UI muestra 1 alumno en la cola y su nombre
        try await esperarEtiqueta(app, "botonEnCola", valor: "1", timeout: 30)
        try await esperarEtiqueta(app, "etiquetaNombre", valor: "Ana", timeout: 30)

        // 6. Pulsar "Siguiente" — el profesor atiende al alumno
        let botonSiguiente = app.descendants(matching: .any).matching(identifier: "botonSiguiente").firstMatch
        XCTAssertTrue(botonSiguiente.waitForExistence(timeout: 10), "Botón siguiente no apareció")
        botonSiguiente.tap()

        // 7. La cola vuelve a 0 y el documento de la cola se elimina en el emulador
        try await esperarEtiqueta(app, "botonEnCola", valor: "0", timeout: 30)
        try await esperarColaVacia(rutaAula: rutaAula, timeout: 30)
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
            throw NSError(domain: "ProfesorFeatureTest", code: 5)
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

    private func buscarAulaPorCodigo(_ codigo: String) async throws -> String {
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
        let primera = json?.first?["document"] as? [String: Any]
        guard let ruta = primera?["name"] as? String else {
            throw NSError(domain: "ProfesorFeatureTest", code: 1)
        }
        return ruta
    }

    private func sembrarAlumno(uidTest: String, nombre: String) async throws {
        let url = urlEmulador("alumnos/\(uidTest)")
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        autenticado(&request)
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "fields": ["nombre": ["stringValue": nombre]],
        ])
        let (_, respuesta) = try await URLSession.shared.data(for: request)
        let status = (respuesta as? HTTPURLResponse)?.statusCode ?? -1
        XCTAssertTrue(status == 200 || status == 204, "No se pudo sembrar el alumno (status \(status))")
    }

    private func sembrarCola(rutaAula: String, alumno: String) async throws {
        let rutaRelativa = rutaAula.replacingOccurrences(of: "projects/turnoclase-eu/databases/(default)/documents/", with: "")
        var request = URLRequest(url: urlEmulador("\(rutaRelativa)/cola"))
        request.httpMethod = "POST"
        autenticado(&request)
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "fields": [
                "alumno": ["stringValue": alumno],
                "timestamp": ["timestampValue": "2026-12-20T00:00:00Z"],
            ],
        ])
        let (_, respuesta) = try await URLSession.shared.data(for: request)
        let status = (respuesta as? HTTPURLResponse)?.statusCode ?? -1
        XCTAssertTrue(status == 200 || status == 204, "No se pudo sembrar la cola (status \(status))")
    }

    private func listarCola(rutaAula: String) async throws -> [[String: Any]] {
        let rutaRelativa = rutaAula.replacingOccurrences(of: "projects/turnoclase-eu/databases/(default)/documents/", with: "")
        var request = URLRequest(url: urlEmulador("\(rutaRelativa)/cola"))
        autenticado(&request)
        let (data, _) = try await URLSession.shared.data(for: request)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return json?["documents"] as? [[String: Any]] ?? []
    }

    // MARK: - UI

    private func esperarCodigoAula(_ app: XCUIApplication, timeout: TimeInterval) async throws -> String {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let boton = app.descendants(matching: .any).matching(identifier: "botonCodigoAula").firstMatch
            if let codigo = textoVisible(boton), codigo.count == 5 {
                return codigo
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        throw NSError(domain: "ProfesorFeatureTest", code: 2)
    }

    private func esperarEtiqueta(_ app: XCUIApplication, _ ident: String, valor: String, timeout: TimeInterval) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let el = app.descendants(matching: .any).matching(identifier: ident).firstMatch
            if let texto = textoVisible(el), texto == valor {
                return
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        XCTFail("La etiqueta \(ident) no se mostró como \(valor) tras \(timeout) s")
        throw NSError(domain: "ProfesorFeatureTest", code: 3)
    }

    private func esperarColaVacia(rutaAula: String, timeout: TimeInterval) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let docs = try? await listarCola(rutaAula: rutaAula), docs.isEmpty {
                return
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        XCTFail("La cola no quedó vacía tras \(timeout) s")
        throw NSError(domain: "ProfesorFeatureTest", code: 4)
    }

    private func textoVisible(_ elemento: XCUIElement) -> String? {
        if let label = elemento.label as? String, !label.isEmpty { return label }
        if let value = elemento.value as? String, !value.isEmpty { return value }
        return nil
    }
}
