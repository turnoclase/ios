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
// PosicionamientoCirculo.swift
// TurnoClase
//
// Geometría de posicionamiento del círculo principal en la pantalla inicial
// y la pantalla de turno.
//
// Reproduce el mismo posicionamiento que la aplicación del profesor
// (pantallas de tamaño regular en horizontal: círculo en la mitad derecha).

import SwiftUI
import TurnoClaseShared

/// Geometría de posicionamiento del círculo principal.
///
/// Replica el cálculo de la aplicación del profesor (`ContentView` /
/// `PantallaCirculo`):
/// - Pantalla principal (iPhone Duo en vertical / iPad en vertical): el círculo
///   se centra en toda la pantalla, desde la parte superior de la safe area
///   hasta el borde inferior de la pantalla.
/// - Modo dividido (iPhone Duo desplegado/parcial e iPad en horizontal): el
///   círculo se centra en la mitad derecha, con el divisor centrado en la bisagra.
struct PosicionamientoCirculo {
    /// Rectángulo sobre el que se centra el círculo (en coordenadas del contenedor).
    let pantallaRect: CGRect
    /// true si el modo dividido (círculo en la mitad derecha) está activo.
    let dosPaneles: Bool
    /// Coordenada X del divisor centrado en la bisagra (solo en modo dividido).
    let divisorX: CGFloat
    /// Alto disponible del pane (desde la parte superior de la safe area hasta
    /// el borde inferior de la pantalla).
    let panelAltura: CGFloat

    /// Calcula la geometría de posicionamiento a partir de la ventana de contenido.
    ///
    /// - Parameters:
    ///   - geo: `GeometryProxy` del `GeometryReader` que rodea el layout.
    ///   - hSizeClass: Clase de tamaño horizontal del contenedor.
    static func calcular(geo: GeometryProxy, hSizeClass: UserInterfaceSizeClass?) -> PosicionamientoCirculo {
        // Pantalla completa (iPhone Duo: ventana + insets laterales/inferiores).
        let pantalla = CGRect(
            x: -geo.safeAreaInsets.leading,
            y: -geo.safeAreaInsets.top,
            width: geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing,
            height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
        )
        let mitad = pantalla.width / 2
        // Altura visible del pane: de la parte superior de la safe area
        // hasta el borde inferior de la pantalla (así la cabecera nunca
        // queda tapada por la barra de estado).
        let panelAltura = geo.size.height + geo.safeAreaInsets.bottom
        // Pane del círculo (modo dividido): exactamente la mitad derecha
        // de la pantalla.
        let paneRect = CGRect(
            x: pantalla.minX + mitad,
            y: 0,
            width: mitad,
            height: panelAltura
        )

        // iPhone Duo desplegado/desplegado parcial e iPad en horizontal:
        // el círculo centrado a la derecha, para que al abrir el Duo se vea lo principal.
        let dosPaneles = hSizeClass == .regular && geo.size.width >= geo.size.height

        let pantallaRect = dosPaneles
            ? paneRect
            : CGRect(
                x: pantalla.minX,
                y: 0,
                width: pantalla.width,
                height: panelAltura
            )

        return PosicionamientoCirculo(
            pantallaRect: pantallaRect,
            dosPaneles: dosPaneles,
            divisorX: pantalla.minX + mitad,
            panelAltura: panelAltura
        )
    }

    /// Layout del círculo para este posicionamiento.
    ///
    /// - Returns: Un `LayoutCirculo` calculado sobre el rectángulo de posición,
    ///   con el mismo tamaño (y posición) que la aplicación del profesor.
    func layout() -> LayoutCirculo {
        LayoutCirculo.calcular(
            size: pantallaRect.size,
            safeAreaInsets: EdgeInsets(),
            pantalla: pantallaRect,
            sizePane: nil,
            tamanoBoton: 72,
            occlusionFrames: [],
            divisionFrames: []
        )
    }
}
