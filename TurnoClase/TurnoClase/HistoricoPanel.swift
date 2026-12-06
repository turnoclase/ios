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
/// con swipe-to-delete. Reutiliza la fila compartida (`FilaAulaLegacy`) y el
/// diálogo de etiqueta del histórico del sheet.
struct HistoricoPanel: View {
    @Binding var historico: [AulaHistorico]
    /// Llamado al tocar la fila de un aula (sin cerrar ninguna vista).
    let onSeleccionar: (AulaHistorico) -> Void

    @State private var modoEdicion: EditMode = .inactive
    @State private var mostrarAlerta: Bool = false
    @State private var aulaParaEtiquetar: AulaHistorico? = nil
    @State private var textoEtiqueta: String = ""

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .center) {
                Text(NSLocalizedString("HISTORICO_TITULO", comment: ""))
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                HStack(alignment: .center) {
                    Spacer()
                    if !historico.isEmpty {
                        Button(modoEdicion == .active
                            ? NSLocalizedString("LISTO", comment: "")
                            : NSLocalizedString("EDITAR", comment: ""))
                        {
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
