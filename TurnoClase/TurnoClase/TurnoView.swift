// Copyright 2015 Ion Jaureguialzo Sarasola.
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
// TurnoView.swift
// TurnoClase
//
// Pantalla de turno: muestra el estado en la cola y permite cancelar o actualizar.

import SwiftUI
import TurnoClaseShared

struct TurnoView: View {
    @ObservedObject var vm: ConexionViewModel

    @Environment(\.horizontalSizeClass) var hSizeClass: UserInterfaceSizeClass?

    var body: some View {
        GeometryReader { geo in
            // Posicionamiento idéntico al de la aplicación del profesor:
            // pantalla completa en vertical; mitad derecha en modo dividido.
            let posicionamiento = PosicionamientoCirculo.calcular(geo: geo, hSizeClass: hSizeClass)
            let layout = posicionamiento.layout()
            let tamanyoCirculo = layout.tamanoCirculo
            let tamanyoBoton: CGFloat = 72
            let centroX = layout.centro.x
            let centroY = layout.centro.y
            let radio = layout.radio

            ZStack {
                Color(.systemBackground).ignoresSafeArea()

                if posicionamiento.dosPaneles, let leftRect = posicionamiento.leftRect {
                    // Panel del histórico de aulas (lado izquierdo)
                    HistoricoPanel(
                        historico: $vm.historicoAulas,
                        onSeleccionar: { aula in vm.cambiarDeAula(codigo: aula.codigo) },
                        codigoActual: vm.codigoAulaActual
                    )
                    .frame(width: leftRect.width, height: leftRect.height)
                    .position(x: leftRect.midX, y: leftRect.midY)

                    // Divisor centrado en la bisagra (mismo estilo que la app del profesor)
                    Rectangle()
                        .fill(Color.secondary.opacity(0.25))
                        .frame(width: 1, height: leftRect.height)
                        .position(x: leftRect.maxX, y: leftRect.midY)
                }

                // Círculo gris principal
                ZStack {
                    // Símbolo de fondo tenue
                    Image.persona
                        .resizable()
                        .scaledToFit()
                        .frame(width: tamanyoCirculo * 0.60,
                               height: tamanyoCirculo * 0.60)
                        .foregroundColor(.black)
                        .opacity(0.025)

                    // Contenido central
                    Group {
                        if vm.cargando {
                            AnimacionPuntos(color: .black, tamanyo: 10)
                        } else if vm.mostrarError {
                            // Error
                            Text(mensajeCentro)
                                .font(.system(size: 22))
                                .multilineTextAlignment(.center)
                                .foregroundColor(.black)
                                .padding(.horizontal, 20)
                        } else {
                            // Mensaje de estado
                            Text(mensajeEstado)
                                .accessibilityIdentifier("mensajeEstado")
                                .font(.system(size: mensajeFontSize))
                                .minimumScaleFactor(0.3)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .foregroundColor(.black)
                                .padding(.horizontal, 20)
                                .frame(maxWidth: tamanyoCirculo - 32)
                        }
                    }
                }
                .frame(width: tamanyoCirculo, height: tamanyoCirculo)
                .background(Circle().foregroundColor(.gris))
                .position(x: centroX, y: centroY)

                // Botón código de aula (amarillo, 30°)
                BotónCircular(
                    titulo: vm.codigoAulaActual,
                    colorFondo: .amarillo,
                    colorTexto: .black,
                    tamanyo: tamanyoBoton
                ) {}
                    .position(posicionEnBorde(angulo: 30, centroX: centroX, centroY: centroY, radio: radio))
                    .accessibilityIdentifier("botonCodigoAula")
                    .accessibilityLabel(vm.codigoAulaActual)

                // Botón cancelar (rojo, -60°)
                BotónCircularIcono(
                    imagen: .equis,
                    colorFondo: .rojo,
                    colorIcono: .white,
                    tamanyo: tamanyoBoton,
                    tamanyoFuente: 36
                ) {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    vm.cancelar()
                }
                .position(posicionEnBorde(angulo: -60, centroX: centroX, centroY: centroY, radio: radio))
                .accessibilityIdentifier("botonCancelar")

                // Botón actualizar/cronómetro (azul, 150°)
                if vm.mostrarCronometro {
                    BotónCircular(
                        titulo: String(format: "%02d:%02d", vm.minutosRestantes, vm.segundosRestantes),
                        colorFondo: .azul,
                        colorTexto: .white,
                        tamanyo: tamanyoBoton,
                        fuente: .system(size: 17, weight: .regular, design: .monospaced)
                    ) {}
                        .position(posicionEnBorde(angulo: 150, centroX: centroX, centroY: centroY, radio: radio))
                        .accessibilityIdentifier("botonActualizar")
                } else if vm.errorRed {
                    // Error de red: botón de recargar para reintentar conexión
                    BotónCircularIcono(
                        imagen: .recargar,
                        colorFondo: .azul,
                        colorIcono: .white,
                        tamanyo: tamanyoBoton
                    ) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        vm.reintentar()
                    }
                    .position(posicionEnBorde(angulo: 150, centroX: centroX, centroY: centroY, radio: radio))
                    .accessibilityIdentifier("botonActualizar")
                } else {
                    BotónCircularIcono(
                        imagen: .recargar,
                        colorFondo: .azul,
                        colorIcono: .white,
                        tamanyo: tamanyoBoton
                    ) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        vm.actualizar()
                    }
                    .opacity(vm.mostrarBotonActualizar ? 1.0 : 0.0)
                    .disabled(!vm.mostrarBotonActualizar)
                    .position(posicionEnBorde(angulo: 150, centroX: centroX, centroY: centroY, radio: radio))
                    .accessibilityIdentifier("botonActualizar")
                }
            }
        }
    }

    // MARK: - Helpers

    /// Texto del centro del círculo cuando hay error.
    /// Si es error de red muestra el mensaje de red; si no, el genérico de aula no encontrada.
    private var mensajeCentro: String {
        vm.errorRed
            ? NSLocalizedString("MENSAJE_ERROR_RED", comment: "")
            : NSLocalizedString("MENSAJE_ERROR", comment: "")
    }

    private var mensajeEstado: String {
        switch vm.estadoTurno {
        case .enCola(let pos):
            return "\(pos)"
        case .esTuTurno:
            return NSLocalizedString("ES_TU_TURNO", comment: "")
        case .volverAEmpezar:
            return NSLocalizedString("VOLVER_A_EMPEZAR", comment: "")
        case .esperando:
            return NSLocalizedString("ESPERA", comment: "")
        case .error(let msg):
            return msg
        }
    }

    private var mensajeFontSize: CGFloat {
        switch vm.estadoTurno {
        case .enCola:
            return 72
        default:
            return 30
        }
    }
}

#Preview {
    TurnoView(vm: ConexionViewModel())
}
