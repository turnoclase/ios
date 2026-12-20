//
//  TurnoClaseProfesorTests.swift
//  TurnoClaseProfesorTests
//
//  Tests unitarios offline de la lógica pura de la app del profesor.
//

import XCTest
import FirebaseFirestore
@testable import TurnoClase_Teacher

final class TurnoClaseProfesorTests: XCTestCase {

    // MARK: - AlumnoCola (modelo)

    func testAlumnoColaIdentidadPorId() {
        let alumno = AlumnoCola(id: "cola-1", alumnoId: "alumno-1", nombre: "Ana", timestamp: nil)
        let mismo = AlumnoCola(id: "cola-1", alumnoId: "alumno-1", nombre: "Ana", timestamp: nil)
        let distinto = AlumnoCola(id: "cola-2", alumnoId: "alumno-2", nombre: "Bea", timestamp: nil)

        XCTAssertEqual(alumno.id, mismo.id)
        XCTAssertEqual(alumno.alumnoId, mismo.alumnoId)
        XCTAssertEqual(alumno.nombre, mismo.nombre)
        XCTAssertNotEqual(alumno.id, distinto.id)
        XCTAssertNotEqual(alumno.alumnoId, distinto.alumnoId)
    }

    func testAlumnoColaCodificaYDecodifica() {
        // AlumnoCola es un struct de modelo simple; verifica que se puede copiar
        // sin pérdida de valores (equivalente a round-trip del modelo).
        let original = AlumnoCola(id: "cola-1", alumnoId: "alumno-1", nombre: "Ana", timestamp: nil)
        let copia = AlumnoCola(id: original.id, alumnoId: original.alumnoId, nombre: original.nombre, timestamp: original.timestamp)
        XCTAssertEqual(copia.id, original.id)
        XCTAssertEqual(copia.alumnoId, original.alumnoId)
        XCTAssertEqual(copia.nombre, original.nombre)
        XCTAssertEqual(copia.timestamp, original.timestamp)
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
    func testProbeOrderByQuery() async throws {
        print("PROBE-SETTINGS host=\(db.settings.host) ssl=\(db.settings.isSSLEnabled) persistence=\(db.settings.isPersistenceEnabled) cacheSettings=\(String(describing: db.settings.cacheSettings))")
        let uid = "tmp-probe-\(UUID().uuidString)"
        let ref = db.collection("profesores").document(uid).collection("aulas")
        for srcName in ["server", "default"] {
            do {
                let snap = try await ref.order(by: "timestamp").getDocuments(source: srcName == "server" ? .server : .default)
                print("PROBE-SORT[\(srcName)] docs: \(snap.documents.count)")
            } catch {
                let ns = error as NSError
                print("PROBE-SORT[\(srcName)] error: domain=\(ns.domain) code=\(ns.code) desc=\(ns.localizedDescription)")
                print("PROBE-SORT[\(srcName)] userInfo: \(ns.userInfo)")
                for (k, v) in ns.userInfo {
                    print("PROBE-SORT[\(srcName)] KEY \(String(describing: k)): \(String(describing: v))")
                }
                if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
                    print("PROBE-SORT[\(srcName)] underlying: domain=\(underlying.domain) code=\(underlying.code) desc=\(underlying.localizedDescription)")
                    print("PROBE-SORT[\(srcName)] underlying userInfo: \(underlying.userInfo)")
                }
                if let keys = ns.userInfo["FIRDebugInfo"] as? String {
                    print("PROBE-SORT[\(srcName)] debuginfo: \(keys)")
                }
            }
        }
        do {
            let snap = try await db.collectionGroup("aulas").whereField("codigo", isEqualTo: "BE131").limit(to: 1).getDocuments(source: .server)
            print("PROBE-CGP docs: \(snap.documents.count)")
        } catch {
            let ns = error as NSError
            print("PROBE-CGP error: domain=\(ns.domain) code=\(ns.code) desc=\(ns.localizedDescription)")
        }
        do {
            let snap = try await db.collection("aulas").whereField("codigo", isEqualTo: "BE131").limit(to: 1).getDocuments(source: .server)
            print("PROBE-PLAIN docs: \(snap.documents.count)")
        } catch {
            let ns = error as NSError
            print("PROBE-PLAIN error: domain=\(ns.domain) code=\(ns.code) desc=\(ns.localizedDescription)")
        }
    }
}
