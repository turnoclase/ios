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
// HistoricoPanel.swift
// TurnoClase
//
// Panel del histórico de aulas para el modo dividido (lado izquierdo).

import SwiftUI
import TurnoClaseShared

/// Panel del histórico de aulas en el modo dividido (lado izquierdo).
///
/// Misma estética que el panel de cola de la aplicación del profesor: cabecera
/// con título y botón de edición, divisor de separación y la lista de aulas
/// con swipe-to-delete. La detección legacy/iOS 26+ (cabecera con aspecto
/// Liquid Glass y filas) es la misma que en el sheet del histórico. Reutiliza
/// `FilaAulaLegacy`/`FilaAula26` y el diálogo de etiqueta del histórico.
struct HistoricoPanel: View {
    @Binding var historico: [AulaHistorico]
    /// Llamado al tocar la fila de un aula (sin cerrar ninguna vista).
    let onSeleccionar: (AulaHistorico) -> Void

    @State private var modoEdicion: EditMode = .inactive
    @State private var mostrarAlerta: Bool = false
    @State private var aulaParaEtiquetar: AulaHistorico? = nil
    @State private var textoEtiqueta: String = ""

    /// true si hay aulas en el histórico.
    private var tieneAulas: Bool { !historico.isEmpty }

    /// Texto del botón de edición (Hecho/Editar).
    private var textoBoton: String {
        modoEdicion == .active
            ? NSLocalizedString("LISTO", comment: "")
            : NSLocalizedString("EDITAR", comment: "")
    }

    var body: some View {
        VStack(spacing: 0) {
            if #available(iOS 26, *) {
                // Cabecera con aspecto Liquid Glass (iOS 26+): píldora de glass
                // con título y botón de edición de aspecto glass.
                HStack(spacing: 8) {
                    Text(NSLocalizedString("HISTORICO_TITULO", comment: ""))
                        .font(.headline)
                        .multilineTextAlignment(.center)
                    Spacer()
                    if tieneAulas {
                        Button(textoBoton) {
                            withAnimation {
                                modoEdicion = modoEdicion == .active ? .inactive : .active
                            }
                        }
                        .buttonStyle(.glass)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .glassEffect(in: .rect(cornerRadius: 18))
                .padding(.horizontal, 16)
                .padding(.top, 18)
            } else {
                // Cabecera legacy (iOS < 26)
                ZStack(alignment: .center) {
                    Text(NSLocalizedString("HISTORICO_TITULO", comment: ""))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                    HStack(alignment: .center) {
                        Spacer()
                        if tieneAulas {
                            Button(textoBoton) {
                                withAnimation {
                                    modoEdicion = modoEdicion == .active ? .inactive : .active
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 10)
            }

            Rectangle()
                .fill(Color.secondary.opacity(0.25))
                .frame(height: 1)

            if historico.isEmpty {
                contenidoVacio
            } else {
                listaAulas
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dialogoEtiqueta(activo: $mostrarAlerta, texto: $textoEtiqueta) {
            if let aula = aulaParaEtiquetar,
               let index = historico.firstIndex(where: { $0.id == aula.id })
            {
                historico[index].etiqueta = textoEtiqueta.trimmingCharacters(in: .whitespacesAndNewlines)
                HistoricoAulas.guardar(historico)
            }
        }
    }

    // MARK: - Contenido del panel

    private var contenidoVacio: some View {
        VStack(spacing: 16) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 48))
                .foregroundColor(.secondary)
            Text(NSLocalizedString("HISTORICO_VACIO", comment: ""))
                .font(.headline)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var listaAulas: some View {
        List {
            ForEach($historico) { $aula in
                if #available(iOS 26, *) {
                    FilaAula26(
                        aula: aula,
                        onSeleccionar: {
                            onSeleccionar(aula)
                        },
                        onEtiquetar: {
                            aulaParaEtiquetar = aula
                            textoEtiqueta = aula.etiqueta
                            mostrarAlerta = true
                        }
                    )
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            eliminar(aula)
                        } label: {
                            Label(NSLocalizedString("ELIMINAR", comment: ""), systemImage: "trash")
                        }
                    }
                } else {
                    FilaAulaLegacy(
                        aula: aula,
                        onSeleccionar: {
                            onSeleccionar(aula)
                        },
                        onEtiquetar: {
                            aulaParaEtiquetar = aula
                            textoEtiqueta = aula.etiqueta
                            mostrarAlerta = true
                        }
                    )
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(NSLocalizedString("ELIMINAR", comment: ""), role: .destructive) {
                            eliminar(aula)
                        }
                    }
                }
            }
            .onDelete { offsets in
                for i in offsets {
                    eliminar(historico[i])
                }
            }
            .onMove { source, destination in
                historico.move(fromOffsets: source, toOffset: destination)
                HistoricoAulas.guardar(historico)
            }
        }
        .environment(\.editMode, $modoEdicion)
    }

    private func eliminar(_ aula: AulaHistorico) {
        historico.removeAll { $0.id == aula.id }
        HistoricoAulas.guardar(historico)
    }
}
