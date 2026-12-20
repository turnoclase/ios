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

    @MainActor
    func testFlujoProfesorPuntaAPunto() async throws {
        // 1. Sembrar el contador global de aulas (la función `nuevoCodigo` lo lee)
        try await sembrarContador()

        // 2. Lanzar la app contra los emuladores, con estado de persistencia limpio
        let app = XCUIApplication()
        app.launchArguments = ["-useEmulators", "-resetTestState", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()

        // 3. La app crea el aula vía Functions: el botón de código muestra un código de 5 letras
        let codigoAula = try await esperarCodigoAula(app, timeout: 30)
        XCTAssertEqual(codigoAula.count, 5, "La app no creó un aula con código de 5 letras")

        // 4. Buscar la aula creada (query de colección agrupada) y sembrar alumno + cola
        let rutaAula = try await buscarAulaPorCodigo(codigoAula)
        try await sembrarAlumno("test-alumno-1", nombre: "Ana")
        try await sembrarCola(rutaAula: rutaAula, alumno: "test-alumno-1")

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

    // MARK: - REST (Firestore emulator)

    private func sembrarContador() async throws {
        // Sembrar/asegurar el contador global de aulas (la función
        // `nuevoCodigo` lo lee y lo incrementa en una transacción).
        // Es idempotente: el documento puede existir de una ejecución previa.
        let url = URL(string: "http://127.0.0.1:8080/v1/projects/turnoclase-eu/databases/(default)/documents/total/aulas")!
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "fields": ["contador": ["integerValue": "0"]],
        ])
        let (_, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode
        XCTAssertTrue(status == 200 || status == 204, "No se pudo sembrar el contador (status \(status ?? -1))")
    }

    private func buscarAulaPorCodigo(_ codigo: String) async throws -> String {
        let url = URL(string: "http://127.0.0.1:8080/v1/projects/turnoclase-eu/databases/(default)/documents:runQuery")!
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
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await URLSession.shared.data(for: request)
        let json = try JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        let primera = json?.first?["document"] as? [String: Any]
        guard let ruta = primera?["name"] as? String else {
            throw NSError(domain: "ProfesorFeatureTest", code: 1)
        }
        return ruta
    }

    private func sembrarAlumno(_ id: String, nombre: String) async throws {
        let url = URL(string: "http://127.0.0.1:8080/v1/projects/turnoclase-eu/databases/(default)/documents/alumnos/\(id)")!
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "fields": ["nombre": ["stringValue": nombre]],
        ])
        _ = try await URLSession.shared.data(for: request)
    }

    private func sembrarCola(rutaAula: String, alumno: String) async throws {
        let rutaRelativa = rutaAula.replacingOccurrences(of: "projects/turnoclase-eu/databases/(default)/documents/", with: "")
        let url = URL(string: "http://127.0.0.1:8080/v1/projects/turnoclase-eu/databases/(default)/documents/\(rutaRelativa)/cola")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "fields": [
                "alumno": ["stringValue": alumno],
                "timestamp": ["timestampValue": "2026-12-20T00:00:00Z"],
            ],
        ])
        _ = try await URLSession.shared.data(for: request)
    }

    private func listarCola(rutaAula: String) async throws -> [[String: Any]] {
        let rutaRelativa = rutaAula.replacingOccurrences(of: "projects/turnoclase-eu/databases/(default)/documents/", with: "")
        let url = URL(string: "http://127.0.0.1:8080/v1/projects/turnoclase-eu/databases/(default)/documents/\(rutaRelativa)/cola")!
        let (data, _) = try await URLSession.shared.data(from: url)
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
