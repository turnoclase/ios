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
// ConexionViewModel.swift
// TurnoClase

import AudioToolbox
import Combine
import Foundation
import SwiftUI

import FirebaseAuth
import FirebaseFirestore
import FirebaseAppCheck

import TurnoClaseShared

// MARK: - Timeout

private func withTimeout<T: Sendable>(segundos: Double, operacion: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await operacion() }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(segundos * 1_000_000_000))
            throw URLError(.timedOut)
        }
        let resultado = try await group.next()!
        group.cancelAll()
        return resultado
    }
}

// MARK: - Estado de la pantalla de turno

enum EstadoTurno {
    case enCola(posicion: Int)
    case esTuTurno
    case volverAEmpezar
    case esperando(segundosRestantes: Int)
    case error(mensaje: String)
}

// MARK: - ViewModel

@MainActor
class ConexionViewModel: ObservableObject {
    // MARK: Datos de entrada (pantalla inicial)

    @Published var codigoAula: String = ""
    @Published var nombreUsuario: String = ""
    @Published var placeholder: String = ""

    // MARK: Histórico de aulas

    @Published var historicoAulas: [AulaHistorico] = []

    // MARK: Estado de navegación

    @Published var mostrandoTurno: Bool = false

    // MARK: Estado pantalla de turno

    @Published var codigoAulaActual: String = ""
    @Published var estadoTurno: EstadoTurno = .enCola(posicion: 0)

    // Cronómetro
    @Published var minutosRestantes: Int = 0
    @Published var segundosRestantes: Int = 0
    @Published var mostrarCronometro: Bool = false
    @Published var mostrarBotonActualizar: Bool = false
    @Published var mostrarError: Bool = false
    @Published var cargando: Bool = true

    /// true cuando el fallo es de red/auth (se muestra el botón de recargar).
    /// false cuando el fallo es por aula no encontrada (solo se muestra el mensaje de error).
    @Published var errorRed: Bool = false

    /// Duración mínima (en segundos) que se muestra la animación de carga.
    var duracionMinimaCarga: Double = 1.0

    // MARK: Propiedades internas

    var uid: String?
    var refAula: DocumentReference?
    var refPosicion: DocumentReference?
    var listenerAula: ListenerRegistration?
    var listenerCola: ListenerRegistration?
    var listenerPosicion: ListenerRegistration?
    private var pantallaTask: Task<Void, Never>?
    var pedirTurno = true
    var atendido = false
    var encolando = false
    var timer: Timer?
    var ultimaPeticion: Date?
    var segundosEspera = 300 // 5 minutos por defecto
    var n = 2 // Para Fastlane snapshot
    private var inicioCarga: Date = .distantPast

    // MARK: - Duración mínima de carga

    /// Inicia la carga y registra el instante de inicio.
    func iniciarCarga() {
        inicioCarga = Date()
        cargando = true
    }

    /// Termina la carga respetando la duración mínima configurada en `duracionMinimaCarga`.
    /// Si la carga fue más rápida que el mínimo, retrasa el ocultado de la animación.
    func terminarCarga() {
        let transcurrido = Date().timeIntervalSince(inicioCarga)
        let restante = duracionMinimaCarga - transcurrido
        if restante > 0 {
            Task {
                try? await Task.sleep(nanoseconds: UInt64(restante * 1_000_000_000))
                self.cargando = false
            }
        } else {
            cargando = false
        }
    }

    // MARK: - Inicialización (pantalla inicial)

    func iniciar() {
        placeholder = Nombres.aleatorio()
        codigoAula = UserDefaults.standard.string(forKey: "codigoAula") ?? ""
        nombreUsuario = UserDefaults.standard.string(forKey: "nombreUsuario") ?? ""
        historicoAulas = HistoricoAulas.cargar()

        #if DEBUG
        if codigoAula.isEmpty {
            codigoAula = "BE131"
            nombreUsuario = placeholder
        }
        #endif
    }

    var puedeConectar: Bool {
        codigoAula.count == 5 && nombreUsuario.count >= 2
    }

    var nombreEfectivo: String {
        nombreUsuario.isEmpty ? placeholder : nombreUsuario
    }

    // MARK: - Conectar al aula (botón siguiente en pantalla inicial)

    func conectar() {
        let codigo = codigoAula.uppercased()
        let nombre = nombreEfectivo

        UserDefaults.standard.set(codigo, forKey: "codigoAula")
        UserDefaults.standard.set(nombre, forKey: "nombreUsuario")

        codigoAulaActual = codigo

        if ModoDemo.activo {
            codigoAulaActual = "BE131"
            estadoTurno = .enCola(posicion: 2)
            mostrandoTurno = true
            return
        }

        // Resetear estado interno por si venimos de un ciclo anterior
        pedirTurno = true
        atendido = false
        encolando = false
        ultimaPeticion = nil   // Limpiar para que el tiempo de espera sea por aula
        iniciarCarga()
        mostrandoTurno = true   // Transición inmediata, sin esperar a la red
        mostrarError = false
        errorRed = false
        estadoTurno = .enCola(posicion: 0)
        reiniciarCronometro()

        Task {
            do {
                log.info("conectar() > signInAnonymously...")
                // Timeout más holgado en arranque en frío: App Check + Auth pueden necesitar
                // renovar tokens de red simultáneamente tras días de inactividad.
                let resultado = try await withTimeout(segundos: 20) {
                   try await Auth.auth().signInAnonymously()
                 }
                log.info("conectar() > signInAnonymously ok: uid=\(resultado.user.uid)")
                 // Tras días de inactividad el token de App Check puede seguir
                 // caducado; forzamos su renovación antes de reconectar.
                await refrescarTokens()
                uid = Auth.auth().currentUser?.uid ?? resultado.user.uid
                log.info("Registrado como usuario con UID: \(uid ??? "[Desconocido]")")
                Task { await actualizarAlumno(nombre: nombre) }
                encolarAlumno(codigo: codigo)
            } catch {
                log.error("Error de inicio de sesión: \(error.localizedDescription) (\(type(of: error)))")
                errorRed = true
                estadoTurno = .error(mensaje: NSLocalizedString("MENSAJE_ERROR_RED", comment: ""))
                actualizarUI()
            }
        }
    }

    // MARK: - Registrar alumno en Firestore

    private func actualizarAlumno(nombre: String) async {
        guard let uid = uid else { return }
        do {
            try await db.collection("alumnos").document(uid).setData(["nombre": nombre], merge: true)
            log.info("Alumno actualizado")
        } catch {
            log.error("Error al actualizar el alumno: \(error.localizedDescription)")
        }
    }

    // MARK: - Buscar aula y encolar

    func encolarAlumno(codigo: String) {
        Task {
            do {
                let querySnapshot = try await withTimeout(segundos: 10) {
                    try await db.collectionGroup("aulas")
                        .whereField("codigo", isEqualTo: codigo)
                        .limit(to: 1)
                        .getDocuments(source: .server)
                }
                if let doc = querySnapshot.documents.first {
                    log.info("Conectado a aula existente")
                    errorRed = false
                    conectarListenerAula(doc)
                } else {
                    log.error("Aula no encontrada")
                    errorRed = false
                    estadoTurno = .error(mensaje: NSLocalizedString("MENSAJE_ERROR", comment: ""))
                    actualizarUI()
                }
            } catch {
                log.warning("Primer intento fallido al conectar al aula: \(error.localizedDescription). Reintentando en 2,5 s...")
                // Reintento automático silencioso: el SDK puede necesitar unos segundos para
                // completar el refresco de tokens de App Check / Auth en arranque en frío.
                do {
                    try await Task.sleep(nanoseconds: 2_500_000_000)
                    let querySnapshot = try await withTimeout(segundos: 10) {
                        try await db.collectionGroup("aulas")
                            .whereField("codigo", isEqualTo: codigo)
                            .limit(to: 1)
                            .getDocuments(source: .server)
                    }
                    if let doc = querySnapshot.documents.first {
                        log.info("Conectado a aula existente (reintento automático)")
                        errorRed = false
                        conectarListenerAula(doc)
                    } else {
                        log.error("Aula no encontrada (reintento automático)")
                        errorRed = false
                        estadoTurno = .error(mensaje: NSLocalizedString("MENSAJE_ERROR", comment: ""))
                        actualizarUI()
                    }
                } catch {
                    log.error("Error al recuperar datos: \(error.localizedDescription)")
                    log.error("Error detail: \(error)")
                    if let nsError = error as NSError? {
                        log.error("NSError domain=\(nsError.domain) code=\(nsError.code) userInfo=\(nsError.userInfo)")
                        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError {
                            log.error("Underlying: \(underlying.localizedDescription) domain=\(underlying.domain)")
                        }
                    }
                    errorRed = true
                    estadoTurno = .error(mensaje: NSLocalizedString("MENSAJE_ERROR_RED", comment: ""))
                    actualizarUI()
                }
            }
        }
    }

    // MARK: - Listeners

    private func conectarListenerAula(_ document: QueryDocumentSnapshot) {
        guard listenerAula == nil else { return }
        listenerAula = document.reference.addSnapshotListener { [weak self] documentSnapshot, _ in
            guard let self = self else { return }
            Task { @MainActor in
                if documentSnapshot?.exists == true,
                   documentSnapshot?.data()?["codigo"] as? String == self.codigoAulaActual
                {
                    self.refAula = documentSnapshot?.reference
                    self.segundosEspera = ((documentSnapshot?.data()?["espera"] as? Int) ?? 5) * 60
                    // Conexión confirmada: ya no hay error de red
                    self.errorRed = false
                    // Registrar en el histórico de aulas
                    self.historicoAulas = HistoricoAulas.registrarConexion(codigo: self.codigoAulaActual)
                    self.conectarListenerCola()
                } else {
                    log.info("El aula ha desaparecido")
                    self.desconectarListeners()
                    self.abandonarCola()
                }
            }
        }
    }

    private func conectarListenerCola() {
        guard listenerCola == nil, let refAula = refAula else { return }
        listenerCola = refAula.collection("cola").addSnapshotListener { [weak self] _, error in
            guard let self = self else { return }
            Task { @MainActor in
                if let error = error {
                    log.error("Error al recuperar datos: \(error.localizedDescription)")
                } else {
                    self.buscarAlumnoEnCola()
                }
            }
        }
    }

    private func conectarListenerPosicion(_ refPos: DocumentReference) {
        guard listenerPosicion == nil else { return }
        listenerPosicion = refPos.addSnapshotListener { [weak self] documentSnapshot, _ in
            guard let self = self else { return }
            Task { @MainActor in
                if documentSnapshot?.exists == false {
                    self.atendido = true
                    log.info("Nos han borrado de la cola")
                    // Fix Bug 2: actualizar la UI inmediatamente sin esperar a listenerCola
                    await self.manejarAtendido()
                }
            }
        }
    }

    // MARK: - Lógica de cola

    private func buscarAlumnoEnCola() {
        guard let uid = uid, let refAula = refAula else { return }
        Task {
            do {
                let resultados = try await refAula.collection("cola")
                             .whereField("alumno", isEqualTo: uid)
                             .limit(to: 1)
                             .getDocuments(source: .server)
                procesarCola(resultados)
             } catch {
                log.error("Error al recuperar datos: \(error.localizedDescription)")
                errorRed = true
                estadoTurno = .error(mensaje: NSLocalizedString("MENSAJE_ERROR_RED", comment: ""))
                actualizarUI()
             }
         }
     }

    /// Forzar la renovación de los tokens de App Check y Auth contra el servidor.
    /// Tras días de inactividad pueden estar caducados y solo se renuevan si se pide
    /// una renovación forzada; de lo contrario las peticiones siguen con un token
    /// expirado y fallan hasta que se cierra la app y se arranca de nuevo.
    ///
    /// Si el SDK rechaza la sesión (p. ej. la sesión guardada pertenece a otra
    /// instancia del emulador), cierra la sesión y crea una cuenta anónima nueva.
    ///
    /// - Returns: true si la sesión se recreó (es nueva); false si se mantuvo.
    @discardableResult
    private func refrescarTokens() async -> Bool {
        let args = ProcessInfo.processInfo.arguments
        if !usarEmuladores(argumentos: args, enTests: NSClassFromString("XCTestCase") != nil), !args.contains("-demoMode") {
            _ = try? await AppCheck.appCheck().token(forcingRefresh: true)
        }
        guard let user = Auth.auth().currentUser else { return false }
        do {
            _ = try await user.getIDTokenResult(forcingRefresh: true)
            return false
        } catch {
            // Solo recrear la sesión si el token es inválido/caducado. Otros errores
            // (red, timeout) se ignoran para no cerrar la sesión guardada.
            let nsError = error as NSError
            let invalido = [
                AuthErrorCode.invalidUserToken.rawValue,
                AuthErrorCode.userTokenExpired.rawValue,
                AuthErrorCode.userNotFound.rawValue,
                AuthErrorCode.userDisabled.rawValue
            ].contains(nsError.code) || Self.esTokenDeRenovacionInvalido(nsError)
            guard invalido else {
                log.error("No se pudo refrescar el token: \(error.localizedDescription)")
                return false
            }
            try? Auth.auth().signOut()
            do {
                _ = try await Auth.auth().signInAnonymously()
                log.info("Sesión recreada tras fallo de renovación del token")
                return true
            } catch {
                log.error("Error al recrear la sesión: \(error.localizedDescription)")
                return false
            }
        }
    }

    /// ¿Es el error de un token de renovación inválido?
    /// El SDK no mapea `INVALID_REFRESH_TOKEN` a un código público: lo entrega como
    /// error interno con la respuesta deserializada en el error subyacente.
    private static func esTokenDeRenovacionInvalido(_ error: NSError) -> Bool {
        guard let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError,
              let mensajes = underlying.userInfo["FIRAuthErrorUserInfoDeserializedResponseKey"] as? [String: AnyHashable],
              let message = mensajes["message"] as? String else {
            return false
        }
        return message.uppercased().contains("INVALID_REFRESH_TOKEN")
    }

    private func procesarCola(_ querySnapshot: QuerySnapshot) {
        guard let refAula = refAula, let uid = uid else { return }
        let docs = querySnapshot.documents

        if !docs.isEmpty {
            // El alumno ya está en la cola
            log.info("Alumno encontrado, ya está en la cola")
            pedirTurno = false
            refPosicion = docs[0].reference
            conectarListenerPosicion(docs[0].reference)
            actualizarPantalla()
        } else if pedirTurno {
            // Fix Bug 2: eliminar !atendido de la condición para evitar el re-encolado
            // involuntario cuando listenerCola llega antes que listenerPosicion
            guard !encolando else { return }
            pedirTurno = false
            encolando = true
            log.info("Alumno no encontrado, lo añadimos")
            Task {
                await recuperarUltimaPeticion()
                if tiempoEsperaRestante() > 0 {
                    encolando = false
                    estadoTurno = .esperando(segundosRestantes: tiempoEsperaRestante())
                    mostrarCronometro = true
                    mostrarBotonActualizar = false
                    mostrarError = false
                    iniciarCronometro()
                    actualizarUI()
                } else {
                    mostrarCronometro = false
                    mostrarBotonActualizar = false
                    mostrarError = false
                    reiniciarCronometro()
                    borrarUltimaPeticion()
                    do {
                        let ref = try await refAula.collection("cola").addDocument(data: [
                            "alumno": uid,
                            "timestamp": FieldValue.serverTimestamp(),
                        ])
                        refPosicion = ref
                        desconectarListenerPosicion()
                        conectarListenerPosicion(ref)
                        actualizarPantalla()
                    } catch {
                        log.error("Error al añadir el documento: \(error.localizedDescription)")
                    }
                    encolando = false
                }
            }
        } else {
            // El alumno fue atendido (borrado de la cola por el profesor).
            // Sólo procesamos el "atendido" si no estamos en mitad de un encolado:
            // si encolando=true el documento aún puede no ser visible localmente.
            guard !encolando else { return }
            log.info("La cola se ha vaciado tras ser atendido")
            Task { await manejarAtendido() }
        }
    }

    // Fix Bug 3: función extraída con task propio para evitar condiciones de carrera entre
    // invocaciones concurrentes de actualizarPantalla
    private func actualizarPantalla() {
        guard let refAula = refAula, let refPosicion = refPosicion else {
            estadoTurno = .error(mensaje: NSLocalizedString("MENSAJE_ERROR", comment: ""))
            actualizarUI()
            return
        }
        pantallaTask?.cancel()
        pantallaTask = Task {
            do {
                let document = try await refPosicion.getDocument(source: .server)
                guard !Task.isCancelled else { return }
                if !document.exists {
                    // Fix Bug 1: el documento fue eliminado (atendido), actualizar estado
                    atendido = true
                    await manejarAtendido()
                    return
                }
                guard let datos = document.data(),
                      let timestamp = datos["timestamp"] as? Timestamp else { return }
                let querySnapshot = try await refAula.collection("cola")
                    .whereField("timestamp", isLessThanOrEqualTo: timestamp)
                    .getDocuments(source: .server)
                guard !Task.isCancelled else { return }
                let posicion = querySnapshot.documents.count
                log.info("Posición en la cola: \(posicion)")
                if posicion > 1 {
                    estadoTurno = .enCola(posicion: posicion - 1)
                } else if posicion == 1 {
                    estadoTurno = .esTuTurno
                }
                terminarCarga()
                actualizarUI()
            } catch {
                if Task.isCancelled { return }
                log.error("Error al actualizar pantalla: \(error.localizedDescription)")
                terminarCarga()
            }
        }
    }

    private func manejarAtendido() async {
        log.info("La cola se ha vaciado tras ser atendido")
        await recuperarUltimaPeticion()
        if segundosEspera > 0, tiempoEsperaRestante() > 0 {
            estadoTurno = .esperando(segundosRestantes: tiempoEsperaRestante())
            mostrarCronometro = true
            mostrarBotonActualizar = false
            mostrarError = false
            iniciarCronometro()
            actualizarUI()
        } else {
            log.info("Mostrando botón para volver a pedir turno")
            reiniciarCronometro()
            borrarUltimaPeticion()
            estadoTurno = .volverAEmpezar
            mostrarCronometro = false
            mostrarBotonActualizar = true
            mostrarError = false
            terminarCarga()
        }
    }

    private func actualizarUI() {
        terminarCarga()
        switch estadoTurno {
        case .esperando:
            mostrarCronometro = true
            mostrarBotonActualizar = false
            mostrarError = false
        case .error:
            mostrarCronometro = false
            mostrarBotonActualizar = false
            mostrarError = true
        default:
            mostrarCronometro = false
            mostrarBotonActualizar = false
            mostrarError = false
        }
    }

    // MARK: - Botones de la pantalla de turno

    /// Reintenta la conexión cuando hubo un error de red/auth.
    /// Siempre pasa por signInAnonymously para garantizar que el ID token
    /// está fresco, independientemente de si uid ya existía.
    func reintentar() {
        log.info("Reintentando conexión...")
        mostrarError = false
        iniciarCarga()
        desconectarListeners()

        let codigo = codigoAulaActual
        let nombre = nombreEfectivo

        Task {
            do {
                let resultado = try await withTimeout(segundos: 20) {
                   try await Auth.auth().signInAnonymously()
                 }
                 // Tras días de inactividad el token de App Check puede seguir
                 // caducado; forzamos su renovación antes de reconectar.
                await refrescarTokens()
                uid = Auth.auth().currentUser?.uid ?? resultado.user.uid
                log.info("Registrado como usuario con UID: \(uid ??? "[Desconocido]")")
                await actualizarAlumno(nombre: nombre)
                encolarAlumno(codigo: codigo)
            } catch {
                log.error("Error al reintentar sign-in: \(error.localizedDescription)")
                terminarCarga()
                // errorRed ya era true, no hace falta cambiarlo
            }
        }
    }

    func cancelar() {
        log.info("Cancelando...")
        reiniciarCronometro()
        desconectarListeners()
        abandonarCola()
    }

    func actualizar() {
        if ModoDemo.activo {
            if n > 0 { estadoTurno = .enCola(posicion: n) }
            else if n == 0 { estadoTurno = .esTuTurno }
            else { estadoTurno = .volverAEmpezar }
            n -= 1
            return
        }
        if atendido {
            log.info("Pidiendo nuevo turno")
            iniciarCarga()
            desconectarListeners()
            atendido = false
            pedirTurno = true
            encolando = false
            encolarAlumno(codigo: codigoAulaActual)
        } else {
            log.info("Ya tenemos turno")
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // MARK: - Cambio rápido de aula

    /// Cambia al aula indicada en el panel histórico: cierra la conexión actual
    /// (eliminando la posición del aula anterior) y solicita turno en el aula
    /// nuevo. Permanece en la pantalla de turno, sin volver a la pantalla inicial.
    func cambiarDeAula(codigo: String) {
        let codigo = codigo.uppercased()
        guard codigo != codigoAulaActual else { return }

        log.info("Cambiando de aula: \(codigoAulaActual) -> \(codigo)")
        desconectarListeners()
        eliminarPosicionActual()

        // Estado interno para el aula nuevo (mismo flujo que actualizar())
        pedirTurno = true
        atendido = false
        encolando = false
        ultimaPeticion = nil
        errorRed = false
        mostrarError = false
        estadoTurno = .enCola(posicion: 0)
        codigoAulaActual = codigo
        codigoAula = codigo
        UserDefaults.standard.set(codigo, forKey: "codigoAula")
        reiniciarCronometro()

        iniciarCarga()

        Task {
            do {
                // Timeout más holgado en arranque en frío (App Check + Auth).
                let resultado = try await withTimeout(segundos: 20) {
                    try await Auth.auth().signInAnonymously()
                }
                await refrescarTokens()
                uid = Auth.auth().currentUser?.uid ?? resultado.user.uid
                log.info("Registrado como usuario con UID: \(uid ??? "[Desconocido]")")
                await actualizarAlumno(nombre: nombreEfectivo)
                encolarAlumno(codigo: codigo)
            } catch {
                log.error("Error al cambiar de aula: \(error.localizedDescription)")
                errorRed = true
                estadoTurno = .error(mensaje: NSLocalizedString("MENSAJE_ERROR_RED", comment: ""))
                mostrarError = true
                terminarCarga()
            }
        }
    }

    /// Elimina la posición en el aula actual en segundo plano (best-effort).
    private func eliminarPosicionActual() {
        guard let refPosicion = refPosicion else { return }
        Task.detached {
            try? await withTimeout(segundos: 5) {
                try await refPosicion.delete()
            }
        }
    }

    // MARK: - Abandono de cola

    private func abandonarCola() {
        // Volver atrás de inmediato, sin esperar a la red
        mostrandoTurno = false
        codigoAulaActual = ""

        // Intentar borrar la posición en segundo plano (best-effort)
        guard let refPosicion = refPosicion else { return }
        Task.detached {
            try? await withTimeout(segundos: 5) {
                try await refPosicion.delete()
            }
        }
    }

    func desconectarListeners() {
        listenerAula?.remove(); listenerAula = nil
        listenerCola?.remove(); listenerCola = nil
        listenerPosicion?.remove(); listenerPosicion = nil
        pantallaTask?.cancel(); pantallaTask = nil
    }

    private func desconectarListenerPosicion() {
        listenerPosicion?.remove()
        listenerPosicion = nil
    }

    // MARK: - Cronómetro

    func iniciarCronometro() {
        guard timer == nil else { return }
        // Actualizar de inmediato para no mostrar 00:00 durante el primer segundo
        tickCronometro()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickCronometro()
            }
        }
    }

    func reiniciarCronometro() {
        timer?.invalidate()
        timer = nil
        minutosRestantes = 0
        segundosRestantes = 0
        mostrarCronometro = false
    }

    private func tiempoEsperaRestante() -> Int {
        guard let ultimaPeticion = ultimaPeticion else { return -1 }
        return segundosEspera - Int(Date().timeIntervalSince(ultimaPeticion))
    }

    private func tickCronometro() {
        let restante = tiempoEsperaRestante()
        if restante >= 0 {
            minutosRestantes = restante / 60
            segundosRestantes = restante % 60
        } else {
            // El tiempo de espera ha expirado: mostrar mensaje y dejar que el usuario pulse el botón
            reiniciarCronometro()
            borrarUltimaPeticion()
            estadoTurno = .volverAEmpezar
            mostrarCronometro = false
            mostrarBotonActualizar = true
            mostrarError = false
            atendido = true
        }
    }

    // MARK: - Última petición (tiempo de espera)

    private func recuperarUltimaPeticion() async {
        guard let uid = uid, let refAula = refAula else { return }
        do {
            let document = try await refAula.collection("espera").document(uid).getDocument()
            if let datos = document.data(), let stamp = datos["timestamp"] as? Timestamp {
                ultimaPeticion = stamp.dateValue()
            }
        } catch {
            log.error("Error al recuperar última petición: \(error.localizedDescription)")
        }
    }

    private func borrarUltimaPeticion() {
        ultimaPeticion = nil
        guard let uid = uid, let refAula = refAula else { return }
        Task {
            do {
                try await refAula.collection("espera").document(uid).delete()
            } catch {
                log.error("Error al borrar última petición: \(error.localizedDescription)")
            }
        }
    }
}
