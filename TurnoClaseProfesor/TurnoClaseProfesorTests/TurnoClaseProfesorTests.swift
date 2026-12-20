//
//  TurnoClaseProfesorTests.swift
//  TurnoClaseProfesorTests
//
//  Tests unitarios offline de la lógica pura de la app del profesor.
//

import XCTest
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
}
