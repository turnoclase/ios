//
//  TurnoClaseSharedTests.swift
//  TurnoClaseSharedTests
//
//  Tests unitarios offline de la librería compartida.
//

import XCTest
import SwiftUI

@testable import TurnoClaseShared

class TurnoClaseSharedTests: XCTestCase {

    // MARK: - LayoutCirculo (existentes)

    func testCalcularVerticalUsaOffsetVertical() {
        let layout = LayoutCirculo.calcular(
            size: CGSize(width: 400, height: 700),
            pantalla: CGRect(x: 0, y: 0, width: 400, height: 700)
        )
        XCTAssertEqual(layout.centro, CGPoint(x: 200 + 8, y: 350 - 30))
    }

    func testCalcularHorizontalUsaOffsetHorizontal() {
        let layout = LayoutCirculo.calcular(
            size: CGSize(width: 700, height: 400),
            pantalla: CGRect(x: 0, y: 0, width: 700, height: 400)
        )
        XCTAssertEqual(layout.centro, CGPoint(x: 350 + 8, y: 200 - 20))
    }

    func testCalcularRespetaOffsetOpticoExplicito() {
        let layout = LayoutCirculo.calcular(
            size: CGSize(width: 700, height: 400),
            pantalla: CGRect(x: 0, y: 0, width: 700, height: 400),
            offsetOptico: CGSize(width: 1, height: 2)
        )
        XCTAssertEqual(layout.centro, CGPoint(x: 350 + 1, y: 200 + 2))
    }

    // MARK: - LayoutCirculo (casos límite)

    func testRectEnEvitaEligeCeldaDeMayorArea() {
        // Marco de oclusión centrado: la celda superior es la de mayor área
        let rect = CGRect(x: 0, y: 0, width: 400, height: 400)
        let frame = CGRect(x: 150, y: 150, width: 100, height: 100)
        let resultado = LayoutCirculo.rectEnEvita(rect: rect, frame: frame)
        XCTAssertNotNil(resultado)
        // La celda superior (y el resto comparadas en área) debe ser válida
        // y separada del frame
        if let resultado = resultado {
            XCTAssertFalse(resultado.intersects(frame))
        }
    }

    func testRectEnEvitaDevuelveNilCuandoNoHayCeldaValida() {
        // Marco de oclusión que cubre toda la pantalla: no queda ninguna celda válida
        let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
        let frame = CGRect(x: -10, y: -10, width: 200, height: 200)
        let resultado = LayoutCirculo.rectEnEvita(rect: rect, frame: frame)
        XCTAssertNil(resultado)
    }

    func testRectEnLadoDeDivisionVerticalEligeLadoMayor() {
        // Frame más alto que ancho: pliegue vertical; gana el lado con mayor área
        let rect = CGRect(x: 0, y: 0, width: 400, height: 200)
        let frame = CGRect(x: 200, y: 0, width: 10, height: 200)
        let resultado = LayoutCirculo.rectEnLadoDeDivision(rect: rect, frame: frame)
        XCTAssertEqual(resultado, CGRect(x: 0, y: 0, width: 200, height: 200))
    }

    func testRectEnLadoDeDivisionHorizontalEligeLadoMayor() {
        // Frame más ancho que alto: pliegue horizontal; gana el lado inferior/superior
        let rect = CGRect(x: 0, y: 0, width: 400, height: 200)
        let frame = CGRect(x: 0, y: 100, width: 400, height: 10)
        let resultado = LayoutCirculo.rectEnLadoDeDivision(rect: rect, frame: frame)
        // El lado superior (alto 100) tiene mayor área que el inferior (alto 90)
        XCTAssertEqual(resultado, CGRect(x: 0, y: 0, width: 400, height: 100))
    }

    func testCalcularLimitaElTamanoMaximo() {
        // Pantalla muy pequeña: la circunferencia limitante actúa
        let layout = LayoutCirculo.calcular(
            size: CGSize(width: 100, height: 100),
            pantalla: CGRect(x: 0, y: 0, width: 100, height: 100)
        )
        // tamano = min(100*0.7, min(100,100) - 2*(36+4)) = min(70, 100-80) = min(70,20) = 20
        XCTAssertEqual(layout.tamanoCirculo, 20)
    }

    func testOffsetOpticoPorDefectoSegúnProporcion() {
        let vertical = LayoutCirculo.offsetOpticoPorDefecto(rect: CGRect(x: 0, y: 0, width: 100, height: 200))
        let horizontal = LayoutCirculo.offsetOpticoPorDefecto(rect: CGRect(x: 0, y: 0, width: 200, height: 100))
        XCTAssertEqual(vertical, CGSize(width: 8, height: -30))
        XCTAssertEqual(horizontal, CGSize(width: 8, height: -20))
    }

    // MARK: - Nombres

    func testNombresAleatorioDevuelveNombreDeLaLista() {
        let nombre = Nombres.aleatorio()
        let listaEs = Nombres.nombres_es
        let listaEn = Nombres.nombres_en
        XCTAssertTrue(
            listaEs.contains(nombre) || listaEn.contains(nombre),
            "El nombre '\(nombre)' debería estar en alguna lista"
        )
    }

    // MARK: - OperadorOpcional (???)

    func testOperadorOpcionalDevuelveValorPresente() {
        let numero: Int? = 42
        XCTAssertEqual(numero ??? "por defecto", "42")
    }

    func testOperadorOpcionalDevuelveDefaultCuandoEsNulo() {
        let numero: Int? = nil
        XCTAssertEqual(numero ??? "por defecto", "por defecto")
    }

    func testOperadorOpcionalConCadenas() {
        let texto: String? = "Hola"
        XCTAssertEqual(texto ??? "otro", "Hola")
    }

    // MARK: - ModoDemo

    func testModoDemoSoloConArgumentoDemoMode() {
        XCTAssertTrue(ModoDemo.activo(argumentos: ["TurnoClase", "-demoMode"]))
        XCTAssertFalse(ModoDemo.activo(argumentos: ["TurnoClase"]))
        XCTAssertFalse(ModoDemo.activo(argumentos: ["-useEmulators"]))
    }
}
