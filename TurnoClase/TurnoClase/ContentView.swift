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
// ContentView.swift
// TurnoClase
//
// Pantalla inicial: introduce el código de aula y el nombre.

import SwiftUI
import TurnoClaseShared
import UIKit

struct ContentView: View {
    @StateObject private var vm = ConexionViewModel()
    @FocusState private var campoActivo: Campo?
    @State private var mostrandoHistorico: Bool = false

    @Environment(\.horizontalSizeClass) var hSizeClass: UserInterfaceSizeClass?

    enum Campo { case aula, nombre }

    var body: some View {
        Group {
            if vm.mostrandoTurno {
                TurnoView(vm: vm)
            } else {
                pantallaInicial
            }
        }
        .onAppear { vm.iniciar() }
        .sheet(isPresented: $mostrandoHistorico) {
            HistoricoAulasView(
                historico: $vm.historicoAulas,
                onSeleccionar: { aula in
                    vm.codigoAula = aula.codigo
                },
                onCerrar: { mostrandoHistorico = false },
                codigoActual: vm.codigoAulaActual
            )
        }
    }

    // MARK: - Pantalla inicial

    private var pantallaInicial: some View {
        GeometryReader { geo in
            // Posicionamiento idéntico al de la aplicación del profesor:
            // pantalla completa en vertical; mitad derecha en modo dividido.
            let posicionamiento = PosicionamientoCirculo.calcular(geo: geo, hSizeClass: hSizeClass)
            let layout = posicionamiento.layout()
            let tamanyoCirculo = layout.tamanoCirculo
            let tamanyoBoton: CGFloat = 72
            let centroX = layout.centro.x
            let centroY = layout.centro.y

            ZStack {
                Color(.systemBackground).ignoresSafeArea()

                if posicionamiento.dosPaneles, let leftRect = posicionamiento.leftRect {
                    // Panel del histórico de aulas (lado izquierdo)
                    HistoricoPanel(
                        historico: $vm.historicoAulas,
                        onSeleccionar: { aula in vm.codigoAula = aula.codigo },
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

                    // Campos de texto
                    VStack(spacing: 3) {
                        Text(NSLocalizedString("AULA", comment: "").uppercased())
                            .font(.system(size: 17, weight: .regular))
                            .foregroundColor(.black)
                            .kerning(1)

                        ZStack(alignment: .trailing) {
                            CampoTexto(
                                texto: $vm.codigoAula,
                                placeholder: "BE131",
                                limite: 5,
                                capitalizacion: .characters,
                                forzarMayusculas: true,
                                teclado: .asciiCapable,
                                botonEnvio: .next
                            )
                            .focused($campoActivo, equals: .aula)
                            .onSubmit { campoActivo = .nombre }
                            .frame(height: 36)
                            .accessibilityIdentifier("campoAula")

                            // Icono de histórico (solo si hay aulas guardadas;
                            // en modo dividido no hace falta: el panel izquierdo
                            // ya muestra el histórico, para no duplicarlo)
                            if !posicionamiento.dosPaneles && !vm.historicoAulas.isEmpty {
                                Button {
                                    campoActivo = nil
                                    mostrandoHistorico = true
                                } label: {
                                    Image(systemName: "line.3.horizontal.decrease.circle")
                                        .font(.system(size: 20))
                                        .foregroundColor(.gray.opacity(0.7))
                                }
                                .padding(.trailing, -2)
                            }
                        }
                        .padding(.vertical, 3)
                        .padding(.horizontal, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 100)
                                .fill(Color.white)
                        )

                        Text(NSLocalizedString("NOMBRE", comment: "").uppercased())
                            .font(.system(size: 17, weight: .regular))
                            .foregroundColor(.black)
                            .kerning(1)
                            .padding(.top, 12)

                        CampoTexto(
                            texto: $vm.nombreUsuario,
                            placeholder: vm.placeholder,
                            limite: 15,
                            capitalizacion: .words,
                            botonEnvio: .go
                        )
                        .focused($campoActivo, equals: .nombre)
                        .onSubmit {
                            campoActivo = nil
                            if vm.puedeConectar { vm.conectar() }
                        }
                        .frame(height: 36)
                        .accessibilityIdentifier("campoNombre")
                        .padding(.vertical, 3)
                        .padding(.horizontal, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 100)
                                .fill(Color.white)
                        )
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 12)
                    .frame(maxWidth: tamanyoCirculo - 16)
                }
                .frame(width: tamanyoCirculo, height: tamanyoCirculo)
                .background(Circle().foregroundColor(.gris))
                .position(x: centroX, y: centroY)
                .onTapGesture { campoActivo = nil }

                // Botón siguiente (azul, sobre el borde a 150°)
                BotónCircularIcono(
                    imagen: .flecha,
                    colorFondo: .azul,
                    colorIcono: .white,
                    tamanyo: tamanyoBoton
                ) {
                    campoActivo = nil
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    vm.conectar()
                }
                .disabled(!vm.puedeConectar)
                .opacity(vm.puedeConectar ? 1.0 : 0.4)
                .accessibilityIdentifier("botonConectar")
                .position(posicionEnBorde(angulo: 150, centroX: centroX, centroY: centroY, radio: layout.radio))
            }
        }
    }
}

#Preview {
    ContentView()
}

// MARK: - CampoTexto

struct CampoTexto: View {
    @Binding var texto: String
    var placeholder: String
    var limite: Int
    var capitalizacion: TextInputAutocapitalization = .never
    var forzarMayusculas: Bool = false
    var teclado: UIKeyboardType = .default
    var botonEnvio: SubmitLabel = .go

    var body: some View {
        TextField("", text: $texto,
                  prompt: Text(placeholder)
                      .foregroundColor(.gray.opacity(0.8)))
            .multilineTextAlignment(.center)
            .font(.system(size: 22, weight: .regular))
            .foregroundColor(.black)
            .textInputAutocapitalization(capitalizacion)
            .autocorrectionDisabled()
            .keyboardType(teclado)
            .submitLabel(botonEnvio)
            .onChange(of: texto) { _, nuevo in
                let procesado: String
                if forzarMayusculas {
                    procesado = String(nuevo.uppercased().prefix(limite))
                } else {
                    procesado = String(nuevo.prefix(limite))
                }
                if procesado != nuevo {
                    texto = procesado
                }
            }
    }
}
