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
// ModoDividido.swift
// TurnoClaseShared
//
// Detección del modo de pantalla dividida (círculo en la mitad derecha,
// panel izquierdo), compartida por la aplicación del alumno y la del profesor.

import SwiftUI

/// Decide si el modo de pantalla dividida está activo.
///
/// - iOS / iPad / iPhone Duo: se activa con tamaño regular horizontal y
///   proporción horizontal de la pantalla (idéntico comportamiento actual).
/// - macOS (Mac Catalyst): se activa siempre que la proporción de la
///   pantalla (la ventana de la app) sea horizontal.
public func modoPantallaDividida(geo: GeometryProxy, hSizeClass: UserInterfaceSizeClass?) -> Bool {
    #if targetEnvironment(macCatalyst)
    return geo.size.width >= geo.size.height
    #else
    return hSizeClass == .regular && geo.size.width >= geo.size.height
    #endif
}
