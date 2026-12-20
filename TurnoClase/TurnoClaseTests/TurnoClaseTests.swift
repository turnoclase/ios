//
//  TurnoClaseTests.swift
//  TurnoClaseTests
//
//  Tests unitarios offline de la lógica pura de la app del alumno.
//

import XCTest
import FirebaseFirestore
@testable import TurnoClase
import TurnoClaseShared

final class TurnoClaseTests: XCTestCase {

    private var historicoAnterior: [AulaHistorico] = []

    override func setUp() {
        super.setUp()
        // Guardar y resetear el histórico para aislar los tests
        historicoAnterior = HistoricoAulas.cargar()
        UserDefaults.standard.removeObject(forKey: "historicoAulas")
    }

    override func tearDown() {
        // Restaurar el histórico previo
        HistoricoAulas.guardar(historicoAnterior)
        super.tearDown()
    }

    // MARK: - HistoricoAulas

    func testCargarDevuelveArrayVacioPorDefecto() {
        XCTAssertEqual(HistoricoAulas.cargar(), [])
    }

    func testRegistrarConexionInsertaCodigoAlPrincipio() {
        let lista = HistoricoAulas.registrarConexion(codigo: "AB12C")
        XCTAssertEqual(lista.count, 1)
        XCTAssertEqual(lista.first?.codigo, "AB12C")
        XCTAssertEqual(lista.first?.etiqueta, "")
    }

    func testRegistrarConexionMueveExistenteAlPrincipioManteniendoEtiqueta() {
        HistoricoAulas.guardar([
            AulaHistorico(codigo: "AAAAA", etiqueta: "Primer"),
            AulaHistorico(codigo: "BBBBB", etiqueta: "Segundo"),
        ])
        let lista = HistoricoAulas.registrarConexion(codigo: "BBBBB")
        XCTAssertEqual(lista.first?.codigo, "BBBBB")
        XCTAssertEqual(lista.first?.etiqueta, "Segundo")
        XCTAssertEqual(lista.count, 2)
    }

    func testRegistrarConexionNuevoCodigoDestructuraYAgregaAlPrincipio() {
        HistoricoAulas.guardar([AulaHistorico(codigo: "AAAAA", etiqueta: "Uno")])
        let lista = HistoricoAulas.registrarConexion(codigo: "BBBBB")
        XCTAssertEqual(lista.count, 2)
        XCTAssertEqual(lista.map(\.codigo), ["BBBBB", "AAAAA"])
    }

    func testGuardarYCargarRoundTrip() {
        let lista = [
            AulaHistorico(codigo: "X1234", etiqueta: "Test"),
            AulaHistorico(codigo: "Y5678"),
        ]
        HistoricoAulas.guardar(lista)
        let cargado = HistoricoAulas.cargar()
        XCTAssertEqual(cargado.count, 2)
        XCTAssertEqual(cargado[0].codigo, "X1234")
        XCTAssertEqual(cargado[0].etiqueta, "Test")
        XCTAssertEqual(cargado[1].codigo, "Y5678")
    }

    // MARK: - KeychainHelper (corre dentro del proceso de la app)

    func testKeychainHelperRoundTrip() {
        let clave = "test-key-\(UUID().uuidString)"
        XCTAssertTrue(KeychainHelper.guardar("valor-test", clave: clave))
        XCTAssertEqual(KeychainHelper.leer(clave: clave), "valor-test")
        XCTAssertTrue(KeychainHelper.guardar("valor-actualizado", clave: clave))
        XCTAssertEqual(KeychainHelper.leer(clave: clave), "valor-actualizado")
        XCTAssertTrue(KeychainHelper.borrar(clave: clave))
        XCTAssertNil(KeychainHelper.leer(clave: clave))
    }

    func testKeychainHelperLeerInexistenteDevuelveNil() {
        XCTAssertNil(KeychainHelper.leer(clave: "test-inexistente-\(UUID().uuidString)"))
    }

    // MARK: - Emuladores (3.2)

    func testUsarEmuladoresConArgumento() {
        XCTAssertTrue(usarEmuladores(argumentos: ["TurnoClase", "-useEmulators"], enTests: false))
    }

    func testUsarEmuladoresSinArgumento() {
        XCTAssertFalse(usarEmuladores(argumentos: ["TurnoClase"], enTests: false))
        XCTAssertFalse(usarEmuladores(argumentos: [], enTests: false))
    }

    func testFirestoreApuntaAlEmuladorAlLanzarConUseEmulators() {
        // El scheme pasa -useEmulators: el AppDelegate debe haber
        // reconfigurado Firestore al emulador local (127.0.0.1:8080).
        XCTAssertEqual(db.settings.host, "127.0.0.1:8080")
    }

    func testUsarEmuladoresEnTests() {
        XCTAssertTrue(usarEmuladores(argumentos: [], enTests: true))
    }
}

// MARK: - TEMP DEBUG PROBE (remove before commit)

final class TempProbeTests: XCTestCase {
    func testProbe() async throws {
        print("PROBE-SETTINGS host=\(db.settings.host) ssl=\(db.settings.isSSLEnabled) persist=\(db.settings.isPersistenceEnabled) cache=\(String(describing: db.settings.cacheSettings))")
        do {
            let snap = try await db.collectionGroup("aulas").whereField("codigo", isEqualTo: "BE131").limit(to: 1).getDocuments(source: .server)
            print("PROBE-CGP[server] docs: \(snap.documents.count)")
        } catch {
            let ns = error as NSError
            print("PROBE-CGP[server] error: domain=\(ns.domain) code=\(ns.code) desc=\(ns.localizedDescription)")
        }
        do {
            let snap = try await refSORT()
            print("PROBE-SORT[server] docs: \(snap.documents.count)")
        } catch {
            let ns = error as NSError
            print("PROBE-SORT[server] error: domain=\(ns.domain) code=\(ns.code) desc=\(ns.localizedDescription)")
        }
        func refSORT() async throws -> QuerySnapshot {
            return try await db.collectionGroup("aulas").order(by: "timestamp").limit(to: 1).getDocuments(source: .server)
        }
    }
}
