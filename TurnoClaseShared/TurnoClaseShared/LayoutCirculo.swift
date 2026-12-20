// Copyright 2026 Ion Jaureguialzo Sarasola.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
//
// LayoutCirculo.swift
// TurnoClaseShared
//
// Cálculo de la geometría del círculo principal y de los botones colgantes
// del borde, con adaptación a iPhone Duo (cámara frontal, pliegue).

import SwiftUI

/// Geometría del diseño principal del círculo.
///
/// Encapsula la lógica de cálculo de tamaño, posición y radio para el círculo
/// grande y para los botones circulares que cuelgan de su borde, de modo que
/// el diseño siga adaptándose naturalmente al tamaño de pantalla y al área
/// útil (p.ej. en iPhone Duo, cuando hay regiones reservadas).
public struct LayoutCirculo {
    /// Diámetro del círculo principal (en puntos).
    public let tamanoCirculo: CGFloat
    /// Radio del círculo principal (en puntos).
    public let radio: CGFloat
    /// Centro del círculo en coordenadas del contenedor (esquina superior izquierda).
    public let centro: CGPoint
    /// Rectángulo útil final sobre el que se calculó el layout (ya sin regiones reservadas).
    public let areaRect: CGRect

    /// Calcula la geometría del layout del círculo principal.
    ///
    /// El círculo se centra en toda la pantalla (no solo en la ventana de
    /// contenido), de modo que permanece visualmente centrado aunque el sistema
    /// reserve un borde lateral para los controles (p.ej. en la pantalla
    /// exterior del iPhone Duo). El tamaño se calcula sobre la ventana de
    /// contenido para que el diseño siga reaccionando al tamaño de pantalla.
    ///
    /// - Parameters:
    ///   - size: Tamaño de la ventana de contenido (`GeometryReader.size`).
    ///   - safeAreaInsets: Safe area insets reportados por el sistema.
    ///   - pantalla: Rectángulo explícito sobre el que centrar el círculo
    ///     (en coordenadas del contenedor). Si es nil, se deriva de `size`
    ///     y `safeAreaInsets` como la pantalla completa.
    ///   - sizePane: Rectángulo explícito sobre el que calcular el tamaño del
    ///     círculo (dimMin y factor de tamaño). Si es nil, se usa el rectángulo
    ///     de `pantalla`. Permite que el círculo se centre en una zona más
    ///     ancha (p.ej. toda la pantalla) con el tamaño del pane más pequeño
    ///     (p.ej. la mitad derecha del modo dividido).
    ///   - tamanoBoton: Diámetro de los botones colgantes del borde (72 pt).
    ///   - factorTamano: Fracción del tamaño mínimo para el círculo (0.70).
    ///   - offsetOptico: Desplazamiento óptico respecto al centro (por defecto
    ///     (8, -30) en vertical y (8, -20) en horizontal).
    ///   - margen: Margen mínimo entre el borde del botón y el borde del rect (4 pt).
    ///   - occlusionFrames: Frames de regiones de oclusión activas (cámara frontal, etc.).
    ///   - divisionFrames: Frames de regiones de división activas (pliegue del iPhone Duo).
    public static func calcular(
        size: CGSize,
        safeAreaInsets: EdgeInsets = EdgeInsets(),
        pantalla: CGRect? = nil,
        sizePane: CGRect? = nil,
        tamanoBoton: CGFloat = 72,
        factorTamano: CGFloat = 0.70,
        offsetOptico: CGSize? = nil,
        margen: CGFloat = 4,
        occlusionFrames: [CGRect] = [],
        divisionFrames: [CGRect] = []
    ) -> LayoutCirculo {
        // Rectángulo de la pantalla completa en coordenadas del contenedor
        let pantalla = pantalla ?? CGRect(
            x: -safeAreaInsets.leading,
            y: -safeAreaInsets.top,
            width: size.width + safeAreaInsets.leading + safeAreaInsets.trailing,
            height: size.height + safeAreaInsets.top + safeAreaInsets.bottom
        )

        let rect = aplicarRegionesReservadas(
            base: pantalla,
            occlusionFrames: occlusionFrames,
            divisionFrames: divisionFrames
        )

        // El tamaño se calcula sobre `sizePane` (rectángulo útil para el tamaño),
        // no sobre `rect` (rectángulo de posición), para que el círculo pueda ser
        // más pequeño que el área de posición (p.ej. el pane del modo dividido).
        let sizePane = sizePane ?? rect

        let dimMin = min(sizePane.width, sizePane.height)
        let tamanoMaximo = dimMin - 2 * (tamanoBoton / 2 + margen)
        let tamano = max(0, min(min(size.width, size.height) * factorTamano, tamanoMaximo))

        // Si no se especifica, el desplazamiento óptico se deriva de la
        // proporción del rectángulo de posición (vertical u horizontal).
        let offsetOptico = offsetOptico ?? offsetOpticoPorDefecto(rect: rect)

        let radio = tamano / 2
        let centro = CGPoint(
            x: rect.midX + offsetOptico.width,
            y: rect.midY + offsetOptico.height
        )

        return LayoutCirculo(tamanoCirculo: tamano, radio: radio, centro: centro, areaRect: rect)
    }

    // MARK: - Cálculo interno

    /// Desplazamiento óptico por defecto según la proporción del rectángulo de
    /// posición del círculo.
    ///
    /// - Vertical: compensación vertical mayor (el peso visual está en la
    ///   parte inferior), (8, -30).
    /// - Horizontal: compensación vertical algo menor, (8, -20).
    static func offsetOpticoPorDefecto(rect: CGRect) -> CGSize {
        if rect.height > rect.width {
            return CGSize(width: 8, height: -30)
        } else {
            return CGSize(width: 8, height: -20)
        }
    }

    /// Aplica las regiones reservadas (oclusión y división) al rect base.
    ///
    /// - Occlusion: el rect se recorta evitando cada región de oclusión activa.
    /// - Division: el rect se divide en cada lado de la región de división y se
    ///   elige el lado con mayor área (el círculo nunca cruza el pliegue).
    private static func aplicarRegionesReservadas(
        base: CGRect,
        occlusionFrames: [CGRect],
        divisionFrames: [CGRect]
    ) -> CGRect {
        var rect = base

        for frame in occlusionFrames where frame.intersects(rect) {
            if let nuevo = rectEnEvita(rect: rect, frame: frame) {
                rect = nuevo
            }
        }

        for frame in divisionFrames where frame.intersects(rect) {
            if let nuevo = rectEnLadoDeDivision(rect: rect, frame: frame) {
                rect = nuevo
            }
        }

        return rect
    }

    /// Elige la región libre que rodea un frame de oclusión.
    ///
    /// Devuelve el rectángulo candidato con mayor área entre las cuatro celdas
    /// (izq, der, arr, abj) que rodean al frame. En caso de empate gana la
    /// celda izquierda (lado principal).
    static func rectEnEvita(rect: CGRect, frame: CGRect) -> CGRect? {
        let candidatos = [
            CGRect(x: rect.minX, y: rect.minY, width: frame.minX - rect.minX, height: rect.height),
            CGRect(x: frame.maxX, y: rect.minY, width: rect.maxX - frame.maxX, height: rect.height),
            CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: frame.minY - rect.minY),
            CGRect(x: rect.minX, y: frame.maxY, width: rect.width, height: rect.maxY - frame.maxY),
        ]
        // OJO: CGRect.width/height devuelven el valor absoluto; hay que
        // comprobar size para descartar candidatos con tamaño negativo.
        let validos = candidatos.filter { $0.size.width > 0 && $0.size.height > 0 }
        return validos.max(by: { ($0.width * $0.height) < ($1.width * $1.height) })
    }

    /// Elige el lado del rectángulo que hay que usar dado el frame de una
    /// región de división (pliegue).
    ///
    /// - Si el frame tiene mayor altura que anchura, el pliegue corre en vertical
    ///   y se elige entre el lado izquierdo y el derecho (empate → izquierdo).
    /// - En otro caso, el pliegue corre en horizontal y se elige entre el lado
    ///   superior y el inferior (empate → inferior).
    static func rectEnLadoDeDivision(rect: CGRect, frame: CGRect) -> CGRect? {
        if frame.height > frame.width {
            let izquierda = CGRect(
                x: rect.minX, y: rect.minY,
                width: frame.minX - rect.minX, height: rect.height
            )
            let derecha = CGRect(
                x: frame.maxX, y: rect.minY,
                width: rect.maxX - frame.maxX, height: rect.height
            )
            let validos = [izquierda, derecha].filter { $0.size.width > 0 && $0.size.height > 0 }
            return validos.max(by: { ($0.width * $0.height) < ($1.width * $1.height) })
        } else {
            let inferior = CGRect(
                x: rect.minX, y: frame.maxY,
                width: rect.width, height: rect.maxY - frame.maxY
            )
            let superior = CGRect(
                x: rect.minX, y: rect.minY,
                width: rect.width, height: frame.minY - rect.minY
            )
            let validos = [inferior, superior].filter { $0.size.width > 0 && $0.size.height > 0 }
            return validos.max(by: { ($0.width * $0.height) < ($1.width * $1.height) })
        }
    }
}

// MARK: - Extracción de regiones reservadas (iPhone Duo)

/// Extrae los frames de las regiones reservadas activas de una vista.
///
/// - Parameters:
///   - geo: `GeometryProxy` del `GeometryReader` que rodea el layout.
/// - Returns: Un par `(occlusion, division)` con un `CGRect` por región activa.
///   En iOS < 27.1 devuelve una par de arrays vacíos (comportamiento actual).
public func regionesReservadas(geo: GeometryProxy) -> (occlusion: [CGRect], division: [CGRect]) {
    if #available(iOS 27.1, *) {
        return (
            geo.reservedRegions(kind: .occlusion).map(\.frame),
            geo.reservedRegions(kind: .division).map(\.frame)
        )
    } else {
        return ([], [])
    }
}
