//
//  TurnoClaseSharedTests.swift
//  TurnoClaseSharedTests
//
//  Created by Ion Jaureguialzo Sarasola on 22/02/2019.
//  Copyright © 2019 Ion Jaureguialzo Sarasola. All rights reserved.
//

import TurnoClaseShared
import XCTest

class TurnoClaseSharedTests: XCTestCase {
    override func setUp() {
        // Put setup code here. This method is called before the invocation of each test method in the class.
    }

    override func tearDown() {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    func testCalcularVerticalUsaOffsetVertical() {
        let layout = LayoutCirculo.calcular(
            size: CGSize(width: 400, height: 700),
            pantalla: CGRect(x: 0, y: 0, width: 400, height: 700)
        )
        XCTAssertEqual(layout.centro, CGPoint(x: 200 + 8, y: 350 - 12))
    }

    func testCalcularHorizontalUsaOffsetHorizontal() {
        let layout = LayoutCirculo.calcular(
            size: CGSize(width: 700, height: 400),
            pantalla: CGRect(x: 0, y: 0, width: 700, height: 400)
        )
        XCTAssertEqual(layout.centro, CGPoint(x: 350 + 12, y: 200 - 8))
    }

    func testCalcularRespetaOffsetOpticoExplicito() {
        let layout = LayoutCirculo.calcular(
            size: CGSize(width: 700, height: 400),
            pantalla: CGRect(x: 0, y: 0, width: 700, height: 400),
            offsetOptico: CGSize(width: 1, height: 2)
        )
        XCTAssertEqual(layout.centro, CGPoint(x: 350 + 1, y: 200 + 2))
    }

    func testExample() {
        // This is an example of a functional test case.
        // Use XCTAssert and related functions to verify your tests produce the correct results.
    }

    func testPerformanceExample() {
        // This is an example of a performance test case.
        self.measure {
            // Put the code you want to measure the time of here.
        }
    }
}
