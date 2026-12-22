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
// AulaViewModel.swift
// TurnoClaseProfesor

import AudioToolbox
import Combine
import Foundation
import SwiftUI

import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions
import FirebaseAppCheck

import Localize_Swift

import TurnoClaseShared

// MARK: - Timeout

private func withTimeout<T: Sendable>(segundos: Double, operacion: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await operacion() }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(segundos * 1000000000))
            throw URLError(.timedOut)
        }
        let resultado = try await group.next()!
        group.cancelAll()
        return resultado
    }
}

// MARK: - Modelo de alumno en cola

struct AlumnoCola: Identifiable {
    let id: String // ID del documento en la subcolección "cola"
    let alumnoId: String // ID del documento en "alumnos"
    let nombre: String
    let timestamp: Timestamp?
}

@MainActor
class AulaViewModel: ObservableObject {
    // MARK: - Estado publicado

    @Published var codigoAula: String = "..."
    @Published var enCola: Int = 0
    @Published var nombreAlumno: String = ""
    @Published var alumnosEnCola: [AlumnoCola] = []
    @Published var numAulas: Int = 0 {
        didSet {
            actualizarPageControl()
        }
    }

    @Published var aulaActual: Int = 0
    @Published var mostrarIndicador: Bool = false
    @Published var invitado: Bool = false
    @Published var PIN: String = "..."
    @Published var etiquetaAula: String = ""
    @Published var tiempoEspera: Int = 5

    @Published var cargando: Bool = true
    @Published var errorRed: Bool = false
    @Published var reintentando: Bool = false

    /// Duración mínima (en segundos) que se muestra la animación de carga.
    var duracionMinimaCarga: Double = 1.0

    // MARK: - Propiedades internas

    // Alertas / diálogos
    @Published var alertaActiva: AlertaAula? = nil

    let MAX_AULAS = 16
    var uid: String?
    var refAula: DocumentReference?
    var refMisAulas: CollectionReference?
    var listenerAula: ListenerRegistration?
    var listenerCola: ListenerRegistration?
    var recuentoAnterior: Int = 0
    lazy var functions = Functions.functions(region: "europe-west1")
    let tiempos = [0, 1, 2, 3, 5, 10, 15, 20, 30, 45, 60]

    // Para evitar actualizaciones del listener mientras se avanza la cola
    var avanzandoCola: Bool = false
    // Para evitar actualizaciones del listener mientras se vacía la cola
    var vaciandoCola: Bool = false
    // Tasks cancelables para actualización de nombre y lista (RC1, RC4)
    private var siguienteTask: Task<Void, Never>?
    private var listaTask: Task<Void, Never>?

    // Para test UI
    var n = 2
    private var inicioCarga: Date = .distantPast

    // MARK: - Duración mínima de carga

    /// Inicia la carga y registra el instante de inicio.
    func iniciarCarga() {
        inicioCarga = Date()
        cargando = true
    }

    /// Termina la carga respetando la duración mínima configurada en `duracionMinimaCarga`.
    func terminarCarga() {
        let transcurrido = Date().timeIntervalSince(inicioCarga)
        let restante = duracionMinimaCarga - transcurrido
        if restante > 0 {
            Task {
                try? await Task.sleep(nanoseconds: UInt64(restante * 1000000000))
                self.cargando = false
            }
        } else {
            cargando = false
        }
    }

    // MARK: - Inicialización

    func iniciar() {
        // Detectar el estado de la conexión de red
        reachability.whenReachable = { [weak self] _ in
            guard let self = self else { return }
            Task { @MainActor in
                guard self.errorRed else { return }
                // reintentar() refresca el token en todos los casos (uid nil o no)
                self.reintentar()
            }
        }

        reachability.whenUnreachable = { [weak self] _ in
            guard let self = self else { return }
            Task { @MainActor in
                self.terminarCarga()
                self.errorRed = true
                self.actualizarAulaUI(codigo: "?", enCola: 0)
                self.nombreAlumno = ""
                self.invitado = false
                self.aulaActual = 0
                self.mostrarIndicador = false
                self.desconectarListeners()
                log.emergency("Red no disponible")
            }
        }

        do {
            try reachability.startNotifier()
        } catch {
            log.error("No se ha podido iniciar el notificador de estado de red")
        }

        log.info("Iniciando la aplicación...")

        // Datos de ejemplo para previsualización en Xcode
        if ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" {
            alumnosEnCola = [
                AlumnoCola(id: "0", alumnoId: "0", nombre: "Marc Watney", timestamp: nil),
                AlumnoCola(id: "1", alumnoId: "1", nombre: "Noa Ark", timestamp: nil)
            ]
            return
        }

        if ModoDemo.activo {
            actualizarAulaUI(codigo: "BE131", enCola: 0)
            nombreAlumno = ""
            PIN = "1234"
            numAulas = 2
        } else {
            actualizarAulaUI(codigo: "...", enCola: 0)
            nombreAlumno = ""
            iniciarCarga()
            errorRed = false
            mostrarIndicador = false
            numAulas = 0

            Auth.auth().signInAnonymously { [weak self] result, error in
                guard let self = self else { return }
                if let resultado = result {
                    Task { @MainActor in
                        self.uid = resultado.user.uid
                        log.info("Registrado como usuario con UID: \(self.uid ??? "[Desconocido]")")
                         let sesionNueva = await self.refrescarTokens()
                         if sesionNueva {
                            // Sesión recreada tras fallo de renovación: el UID anterior
                            // queda obsoleto; se reescribe con la sesión nueva.
                            self.uid = Auth.auth().currentUser?.uid ?? self.uid
                            KeychainHelper.guardar(self.uid ?? "", clave: "uidAnterior")
                         } else {
                            let uidAnterior = self.leerUidAnterior()
                            if !uidAnterior.isEmpty && uidAnterior != self.uid {
                                self.uid = uidAnterior
                                log.info("Ya estaba registrado con UID: \(uidAnterior)")
                            } else {
                                KeychainHelper.guardar(self.uid ?? "", clave: "uidAnterior")
                            }
                         }

                        let codigoAulaConectada = UserDefaults.standard.string(forKey: "codigoAulaConectada") ?? ""
                        let pinConectada = UserDefaults.standard.string(forKey: "pinConectada") ?? ""

                        if !codigoAulaConectada.isEmpty && !pinConectada.isEmpty {
                            self.buscarAula(codigo: codigoAulaConectada, pin: pinConectada)
                        } else {
                            self.conectarAula()
                        }
                    }
                } else {
                    Task { @MainActor in
                        log.error("Error de inicio de sesión: \(error!.localizedDescription)")
                        self.terminarCarga()
                        self.errorRed = true
                        self.actualizarAulaUI(codigo: "?", enCola: 0)
                    }
                }
            }
        }
    }

    // MARK: - Conectar aula

    func conectarAula(posicion: Int = 0) {
        guard let uid = uid else { return }
        iniciarCarga()
        refMisAulas = db.collection("profesores").document(uid).collection("aulas")
        Task {
            do {
                let querySnapshot = try await withTimeout(segundos: 10) {
                    try await self.refMisAulas?.order(by: "timestamp").getDocuments(source: .default)
                }
                let total = querySnapshot?.documents.count ?? 0
                numAulas = total
                if posicion >= 0 && posicion < total {
                    if let seleccionada = querySnapshot?.documents[posicion] {
                        log.info("Conectado a aula existente")
                        refAula = seleccionada.reference
                        conectarListener()
                    }
                } else {
                    log.info("Creando nueva aula...")
                    crearAula()
                }
            } catch {
                log.warning("Primer intento fallido al conectar al aula: \(error.localizedDescription). Reintentando en 2,5 s...")
                do {
                    try await Task.sleep(nanoseconds: 2_500_000_000)
                    let querySnapshot = try await withTimeout(segundos: 10) {
                        try await self.refMisAulas?.order(by: "timestamp").getDocuments(source: .default)
                    }
                    let total = querySnapshot?.documents.count ?? 0
                    numAulas = total
                    if posicion >= 0 && posicion < total {
                        if let seleccionada = querySnapshot?.documents[posicion] {
                            log.info("Conectado a aula existente (reintento automático)")
                            refAula = seleccionada.reference
                            conectarListener()
                        }
                    } else {
                        log.info("Creando nueva aula (reintento automático)...")
                        crearAula()
                    }
                } catch {
                    log.error("Error al recuperar la lista de aulas: \(error.localizedDescription)")
                    terminarCarga()
                    errorRed = true
                    actualizarAulaUI(codigo: "?", enCola: 0)
                }
            }
        }
    }

    // MARK: - Crear / añadir aula

    func crearAula() {
        mostrarIndicador = true
        Task {
            do {
                let ref = try await crearNuevaAula()
                refAula = ref
                conectarListener()
            } catch {
                let nsError = error as NSError
                log.error("Error al crear el aula: \(nsError.domain) \(nsError.code) \(nsError.userInfo)")
                terminarCarga()
                errorRed = true
                actualizarAulaUI(codigo: "?", enCola: 0)
            }
        }
    }

    func anyadirAula() {
        mostrarIndicador = true
        Task {
            do {
                _ = try await crearNuevaAula()
            } catch {
                log.error("Error al crear el aula: \(error.localizedDescription)")
            }
        }
    }

    @discardableResult
    private func crearNuevaAula() async throws -> DocumentReference? {
        let result = try await functions.httpsCallable("nuevoCodigo").call(["keepalive": false])
        guard let codigo = (result.data as? [String: Any])?["codigo"] as? String else { return nil }
        log.info("Nuevo código de aula: \(codigo)")

        let datos: [String: Any] = [
            "codigo": codigo,
            "timestamp": FieldValue.serverTimestamp(),
            "pin": String(format: "%04d", Int.random(in: 0 ... 9999)),
            "espera": 5,
        ]

        let ref = try await refMisAulas?.addDocument(data: datos)
        log.info("Aula creada")

        numAulas += 1

        return ref
    }

    // MARK: - Listeners

    func conectarListener() {
        guard listenerAula == nil, let refAula = refAula else { return }
        listenerAula = refAula.addSnapshotListener { [weak self] documentSnapshot, error in
            guard let self = self else { return }
            Task { @MainActor in
                if let error = error {
                    log.error("Error en listener de aula: \(error.localizedDescription)")
                    self.terminarCarga()
                    self.errorRed = true
                    self.actualizarAulaUI(codigo: "?", enCola: 0)
                    return
                }
                if documentSnapshot?.exists == true {
                    if let aula = documentSnapshot?.data() {
                        log.info("Actualizando datos del aula...")
                        self.terminarCarga()
                        self.errorRed = false
                        self.actualizarAulaUI(codigo: aula["codigo"] ??? "?")
                        self.PIN = aula["pin"] ??? "?"
                        self.tiempoEspera = aula["espera"] as? Int ?? 5
                        self.etiquetaAula = aula["etiqueta"] ??? ""

                        if self.listenerCola == nil {
                            self.listenerCola = self.refAula?.collection("cola").addSnapshotListener { [weak self = self] querySnapshot, error in
                                guard let self = self else { return }
                                Task { @MainActor in
                                    if let error = error {
                                        log.error("Error al recuperar datos: \(error.localizedDescription)")
                                        self.terminarCarga()
                                        self.errorRed = true
                                    } else if let snapshot = querySnapshot {
                                        self.errorRed = false
                                        let docs = snapshot.documents
                                            .sorted { ($0.data()["timestamp"] as? Timestamp)?.seconds ?? 0
                                                < ($1.data()["timestamp"] as? Timestamp)?.seconds ?? 0
                                            }
                                        self.actualizarContador(docs.count)
                                        // Actualizar la lista de alumnos en cola (RC1: cancelable)
                                        if !self.vaciandoCola {
                                            self.listaTask?.cancel()
                                            self.listaTask = Task {
                                                await self.actualizarListaAlumnosEnCola(docs: docs)
                                            }
                                        }
                                        if !self.avanzandoCola && !self.vaciandoCola {
                                            // Mostrar siguiente alumno (RC4: cancelable)
                                            self.siguienteTask?.cancel()
                                            self.siguienteTask = Task {
                                                await self.mostrarSiguienteDesdeSnapshot(docs: docs)
                                                if !Task.isCancelled {
                                                    self.feedbackTactilNotificacion()
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                } else {
                    log.info("El aula ha desaparecido")
                    if !self.invitado {
                        self.actualizarAulaUI(codigo: "?", enCola: 0)
                        self.PIN = "?"
                        self.desconectarListeners()
                        self.iniciarCarga()
                        self.conectarAula()
                    } else {
                        self.desconectarAula()
                    }
                }
            }
        }
    }

    func desconectarListeners() {
        listenerAula?.remove()
        listenerAula = nil
        listenerCola?.remove()
        listenerCola = nil
        siguienteTask?.cancel()
        siguienteTask = nil
        listaTask?.cancel()
        listaTask = nil
    }

    // Muestra el nombre del primer alumno a partir del snapshot del listener de cola.
    // No requiere consultas adicionales al servidor para el caso pasivo.
    private func mostrarSiguienteDesdeSnapshot(docs: [QueryDocumentSnapshot]) async {
        guard let primerDoc = docs.first,
              let alumnoId = primerDoc.data()["alumno"] as? String
        else {
            nombreAlumno = ""
            return
        }
        do {
            // Usar .default: resuelve con caché local si está disponible,
            // o del servidor si no. Nunca bloquea indefinidamente.
            let alumnoDoc = try await db.collection("alumnos").document(alumnoId).getDocument()
            guard !Task.isCancelled else { return }
            if alumnoDoc.exists, let alumno = alumnoDoc.data() {
                nombreAlumno = alumno["nombre"] as? String ?? "?"
            } else {
                nombreAlumno = "?"
            }
        } catch {
            log.error("Error al obtener nombre de alumno: \(error.localizedDescription)")
            if !Task.isCancelled { nombreAlumno = "?" }
        }
    }

    // Construye la lista de alumnos en cola resolviendo los nombres desde Firestore.
    private func actualizarListaAlumnosEnCola(docs: [QueryDocumentSnapshot]) async {
        var lista: [AlumnoCola] = []
        for doc in docs {
            guard !Task.isCancelled else { return }
            guard let alumnoId = doc.data()["alumno"] as? String else { continue }
            let ts = doc.data()["timestamp"] as? Timestamp
            var nombre = "?"
            do {
                let alumnoDoc = try await db.collection("alumnos").document(alumnoId).getDocument()
                if alumnoDoc.exists, let data = alumnoDoc.data() {
                    nombre = data["nombre"] as? String ?? "?"
                }
            } catch {
                log.error("Error al obtener nombre de alumno: \(error.localizedDescription)")
            }
            lista.append(AlumnoCola(id: doc.documentID, alumnoId: alumnoId, nombre: nombre, timestamp: ts))
        }
        guard !Task.isCancelled else { return }
        alumnosEnCola = lista
    }

    // Elimina un alumno de la cola sin darlo por atendido.
    // El alumno podrá pedir turno de nuevo inmediatamente.
    func eliminarAlumnoDeCola(_ alumno: AlumnoCola) {
        Task {
            do {
                try await refAula?.collection("cola").document(alumno.id).delete()
                log.info("Alumno \(alumno.nombre) eliminado de la cola")
            } catch {
                log.error("Error al eliminar alumno de la cola: \(error.localizedDescription)")
            }
        }
    }

    // Vacía la cola completa eliminando todos los documentos en una sola transacción batch.
    // Al ser atómica, el listener sólo recibe un único evento con la cola ya vacía,
    // eliminando la condición de carrera de los borrados secuenciales.
    func vaciarCola() {
        // Resetear el estado local inmediatamente para que la UI se limpie al instante.
        nombreAlumno = ""
        alumnosEnCola = []
        // Cancelar tasks pendientes de nombre/lista ya que la cola va a vaciarse
        siguienteTask?.cancel()
        listaTask?.cancel()
        vaciandoCola = true
        Task {
            do {
                guard let refAula = refAula else {
                    vaciandoCola = false
                    return
                }
                let snapshot = try await refAula.collection("cola").getDocuments()
                guard !snapshot.documents.isEmpty else {
                    log.info("Cola ya estaba vacía")
                    vaciandoCola = false
                    return
                }
                let batch = db.batch()
                for doc in snapshot.documents {
                    batch.deleteDocument(doc.reference)
                }
                try await batch.commit()
                log.info("Cola vaciada (\(snapshot.documents.count) alumnos eliminados)")
            } catch {
                log.error("Error al vaciar la cola: \(error.localizedDescription)")
            }
            vaciandoCola = false
        }
    }

    // MARK: - Mostrar siguiente

    func mostrarSiguiente(avanzarCola: Bool = false) {
        log.info("Mostrando el siguiente alumno...")
        guard let refAula = refAula else { return }
        if avanzarCola { avanzandoCola = true }
        Task {
            do {
                let querySnapshot = try await refAula.collection("cola").order(by: "timestamp").getDocuments(source: .server)
                let docs = querySnapshot.documents
                guard docs.count > 0 else {
                    log.info("Cola vacía")
                    nombreAlumno = codigoAula != "?" ? "" : "No hay conexión de red".localized()
                    avanzandoCola = false
                    return
                }
                let refPosicion = docs[0].reference
                let posicionDoc = try await refPosicion.getDocument(source: .server)
                guard let posicion = posicionDoc.data(),
                      let alumnoId = posicion["alumno"] as? String
                else {
                    avanzandoCola = false
                    return
                }
                let alumnoDoc = try await db.collection("alumnos").document(alumnoId).getDocument(source: .server)
                if alumnoDoc.exists, let alumno = alumnoDoc.data() {
                    if avanzarCola {
                        // Mover el alumno actual a espera y borrarlo de la cola
                        try await refAula.collection("espera").document(alumnoId).setData([
                            "timestamp": FieldValue.serverTimestamp(),
                        ])
                        try await refPosicion.delete()
                        // Mostrar el siguiente alumno en cola (si lo hay)
                        await mostrarSiguienteDesdeFirestore(refAula: refAula, docs: docs)
                        avanzandoCola = false
                    } else {
                        nombreAlumno = alumno["nombre"] as? String ?? "?"
                    }
                } else {
                    log.error("El alumno no existe")
                    nombreAlumno = "?"
                    avanzandoCola = false
                }
            } catch {
                log.error("Error al recuperar datos: \(error.localizedDescription)")
                avanzandoCola = false
            }
        }
    }

    // Muestra el siguiente alumno en la cola (el que queda tras avanzar)
    private func mostrarSiguienteDesdeFirestore(refAula: DocumentReference, docs: [QueryDocumentSnapshot]) async {
        // Si había más de un alumno, el siguiente es docs[1]
        guard docs.count > 1 else {
            log.info("No hay más alumnos en cola")
            nombreAlumno = ""
            return
        }
        do {
            let refSiguiente = docs[1].reference
            let siguienteDoc = try await refSiguiente.getDocument(source: .server)
            guard let posicion = siguienteDoc.data(),
                  let alumnoId = posicion["alumno"] as? String
            else {
                nombreAlumno = ""
                return
            }
            let alumnoDoc = try await db.collection("alumnos").document(alumnoId).getDocument(source: .server)
            if alumnoDoc.exists, let alumno = alumnoDoc.data() {
                nombreAlumno = alumno["nombre"] as? String ?? "?"
            } else {
                nombreAlumno = ""
            }
        } catch {
            log.error("Error al recuperar el siguiente alumno: \(error.localizedDescription)")
            nombreAlumno = ""
        }
    }

    // MARK: - Buscar aula (invitado)

    func buscarAula(codigo: String?, pin: String?) {
        guard let codigo = codigo, let pin = pin else { return }
        log.debug("Buscando UID del aula: \(codigo):\(pin)")
        iniciarCarga()
        errorRed = false
        Task {
            do {
                let querySnapshot = try await withTimeout(segundos: 10) {
                    try await db.collectionGroup("aulas")
                        .whereField("codigo", isEqualTo: codigo.uppercased())
                        .whereField("pin", isEqualTo: pin)
                        .getDocuments(source: .server)
                }
                if querySnapshot.documents.count > 0 {
                    log.info("Aula encontrada: \(codigo)")
                    UserDefaults.standard.set(codigo, forKey: "codigoAulaConectada")
                    UserDefaults.standard.set(pin, forKey: "pinConectada")
                    desconectarListeners()
                    invitado = true
                    refAula = querySnapshot.documents.first?.reference
                    conectarListener()
                } else {
                    log.error("Aula no encontrada")
                    terminarCarga()
                    if UserDefaults.standard.string(forKey: "codigoAulaConectada") == nil {
                        alertaActiva = .errorConexion
                    }
                    desconectarAula()
                }
            } catch {
                log.warning("Primer intento fallido al buscar aula: \(error.localizedDescription). Reintentando en 2,5 s...")
                do {
                    try await Task.sleep(nanoseconds: 2_500_000_000)
                    let querySnapshot = try await withTimeout(segundos: 10) {
                        try await db.collectionGroup("aulas")
                            .whereField("codigo", isEqualTo: codigo.uppercased())
                            .whereField("pin", isEqualTo: pin)
                            .getDocuments(source: .server)
                    }
                    if querySnapshot.documents.count > 0 {
                        log.info("Aula encontrada: \(codigo) (reintento automático)")
                        UserDefaults.standard.set(codigo, forKey: "codigoAulaConectada")
                        UserDefaults.standard.set(pin, forKey: "pinConectada")
                        desconectarListeners()
                        invitado = true
                        refAula = querySnapshot.documents.first?.reference
                        conectarListener()
                    } else {
                        log.error("Aula no encontrada (reintento automático)")
                        terminarCarga()
                        if UserDefaults.standard.string(forKey: "codigoAulaConectada") == nil {
                            alertaActiva = .errorConexion
                        }
                        desconectarAula()
                    }
                } catch {
                    log.error("Error al recuperar datos: \(error.localizedDescription)")
                    terminarCarga()
                    errorRed = true
                    actualizarAulaUI(codigo: "?", enCola: 0)
                }
            }
        }
    }

    func desconectarAula() {
        UserDefaults.standard.removeObject(forKey: "codigoAulaConectada")
        UserDefaults.standard.removeObject(forKey: "pinConectada")
        invitado = false
        desconectarListeners()
        conectarAula(posicion: aulaActual)
    }

    // MARK: - Reintentar conexión

    func reintentar() {
        guard !reintentando else { return }
        reintentando = true
        // No tocamos errorRed aquí: el icono de recargar se mantiene hasta que
        // conectarListener() confirme éxito y ponga errorRed = false.
        desconectarListeners()
        iniciarCarga()

        // Si ya tenemos uid, refrescamos el token de forma preventiva antes de reconectar.
        // El token puede estar caducado tras días de inactividad aunque uid no sea nil.
        if uid != nil {
            Task { @MainActor in
                 // El token de App Check (y el de Auth) puede seguir caducado
                 // tras días de inactividad; forzamos la renovación de ambos.
                 let sesionNueva = await self.refrescarTokens()
                 if sesionNueva {
                    // Sesión recreada tras fallo de renovación: reescribir el UID guardado.
                    self.uid = Auth.auth().currentUser?.uid ?? self.uid
                    KeychainHelper.guardar(self.uid ?? "", clave: "uidAnterior")
                 }
                let codigoAulaConectada = UserDefaults.standard.string(forKey: "codigoAulaConectada") ?? ""
                let pinConectada = UserDefaults.standard.string(forKey: "pinConectada") ?? ""
                if !codigoAulaConectada.isEmpty, !pinConectada.isEmpty {
                    self.buscarAula(codigo: codigoAulaConectada, pin: pinConectada)
                } else {
                    self.conectarAula(posicion: self.aulaActual)
                }
                self.reintentando = false
            }
            return
        }

        // Si uid es nil (App Check o Auth fallaron), hay que obtener una sesión válida.
        // Primero intentamos refrescar la sesión existente (lo más habitual: App Check
        // falló pero Firebase Auth ya tiene un usuario en caché del arranque anterior).
        // Forzar el refresco del token garantiza que Firestore recibirá un JWT fresco
        // que corresponde al UID activo, evitando "Missing or insufficient permissions".
        if let currentUser = Auth.auth().currentUser {
            Task { @MainActor in
                // Fuerza la renovación del token de Auth para que Firestore lo acepte.
                let sesionNueva = await self.refrescarTokens()
                if sesionNueva {
                    // Sesión recreada tras fallo de renovación: reescribir el UID guardado.
                    self.uid = Auth.auth().currentUser?.uid ?? currentUser.uid
                    KeychainHelper.guardar(self.uid ?? "", clave: "uidAnterior")
                } else {
                    self.uid = currentUser.uid
                    // Aplicar la misma lógica de uidAnterior que en iniciar()
                    let uidAnterior = self.leerUidAnterior()
                    if !uidAnterior.isEmpty && uidAnterior != self.uid {
                        self.uid = uidAnterior
                        log.info("Ya estaba registrado con UID: \(uidAnterior)")
                    } else {
                        KeychainHelper.guardar(self.uid ?? "", clave: "uidAnterior")
                    }
                }

                let codigoAulaConectada = UserDefaults.standard.string(forKey: "codigoAulaConectada") ?? ""
                let pinConectada = UserDefaults.standard.string(forKey: "pinConectada") ?? ""
                if !codigoAulaConectada.isEmpty && !pinConectada.isEmpty {
                    self.buscarAula(codigo: codigoAulaConectada, pin: pinConectada)
                } else {
                    self.conectarAula(posicion: self.aulaActual)
                }
                self.reintentando = false
            }
            return
        }

        // No hay ninguna sesión activa: creamos una nueva cuenta anónima.
        Auth.auth().signInAnonymously { [weak self] result, error in
            guard let self = self else { return }
            if let resultado = result {
                Task { @MainActor in
                    self.uid = resultado.user.uid
                    log.info("Registrado como usuario con UID: \(self.uid ??? "[Desconocido]")")
                         let sesionNueva = await self.refrescarTokens()
                         if sesionNueva {
                            // Sesión recreada tras fallo de renovación: reescribir el UID guardado.
                            self.uid = Auth.auth().currentUser?.uid ?? self.uid
                            KeychainHelper.guardar(self.uid ?? "", clave: "uidAnterior")
                         } else {
                            // Aplicar la misma lógica de uidAnterior que en iniciar()
                            let uidAnterior = self.leerUidAnterior()
                            if !uidAnterior.isEmpty && uidAnterior != self.uid {
                                self.uid = uidAnterior
                                log.info("Ya estaba registrado con UID: \(uidAnterior)")
                            } else {
                                KeychainHelper.guardar(self.uid ?? "", clave: "uidAnterior")
                            }
                         }

                    let codigoAulaConectada = UserDefaults.standard.string(forKey: "codigoAulaConectada") ?? ""
                    let pinConectada = UserDefaults.standard.string(forKey: "pinConectada") ?? ""
                    if !codigoAulaConectada.isEmpty && !pinConectada.isEmpty {
                        self.buscarAula(codigo: codigoAulaConectada, pin: pinConectada)
                    } else {
                        self.conectarAula(posicion: self.aulaActual)
                    }
                    self.reintentando = false
                }
            } else {
                Task { @MainActor in
                    log.error("Error al reintentar sign-in: \(error?.localizedDescription ?? "desconocido")")
                    self.terminarCarga()
                    self.reintentando = false
                    // errorRed ya era true, no hace falta cambiarlo
                    self.actualizarAulaUI(codigo: "?", enCola: 0)
                }
            }
        }
    }

    // MARK: - Borrar aula

    func borrarAulaReconectar(codigo: String) {
        mostrarIndicador = true
        desconectarListeners()
        Task {
            do {
                let querySnapshot = try await refMisAulas?
                    .whereField("codigo", isEqualTo: codigo.uppercased())
                    .getDocuments(source: .server)
                guard let ref = querySnapshot?.documents.first?.reference else { return }
                try await ref.delete()
                log.info("Aula borrada")
                numAulas -= 1
                if aulaActual == numAulas {
                    aulaActual = max(0, aulaActual - 1)
                }
                conectarAula(posicion: aulaActual)
            } catch {
                log.error("Error al borrar el aula: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Actualizar etiqueta

    func actualizarEtiqueta(_ nuevaEtiqueta: String) {
        etiquetaAula = nuevaEtiqueta.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                try await refAula?.updateData(["etiqueta": etiquetaAula])
                log.info("Aula actualizada")
            } catch {
                log.error("Error al actualizar el aula: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Actualizar tiempo de espera

    func actualizarTiempoEspera(_ tiempo: Int) {
        tiempoEspera = tiempo
        log.info("Establecer tiempo de espera en \(tiempo) minutos...")
        Task {
            do {
                try await refAula?.updateData(["espera": tiempo])
                log.info("Aula actualizada")
            } catch {
                log.error("Error al actualizar el aula: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Navegación entre aulas

    func aulaAnterior() {
        if !invitado, numAulas > 1, aulaActual > 0 {
            aulaActual -= 1
            log.debug("Aula anterior")
            desconectarListeners()
            conectarAula(posicion: aulaActual)
        }
    }

    func aulaSiguiente() {
        if !invitado, numAulas > 1, aulaActual < numAulas - 1 {
            aulaActual += 1
            log.debug("Aula siguiente")
            desconectarListeners()
            conectarAula(posicion: aulaActual)
        }
    }

    // MARK: - Helpers privados

    private func actualizarAulaUI(codigo: String) {
        codigoAula = codigo
        log.info("Código de aula: \(codigo)")
    }

    private func actualizarAulaUI(codigo: String, enCola: Int) {
        actualizarAulaUI(codigo: codigo)
        actualizarContador(enCola)
    }

    private func actualizarContador(_ recuento: Int) {
        let sonidoActivado = UserDefaults.standard.bool(forKey: "QUEUE_NOT_EMPTY_SOUND")
        if sonidoActivado, recuentoAnterior == 0, recuento == 1 {
            #if targetEnvironment(macCatalyst)
            AudioServicesPlaySystemSound(SystemSoundID(0x00001000))
            #else
            AudioServicesPlaySystemSound(SystemSoundID(1315))
            #endif
        }
        recuentoAnterior = recuento
        enCola = recuento
        log.info("Alumnos en cola: \(recuento)")
    }

    private func actualizarPageControl() {
        mostrarIndicador = false
    }

    private func feedbackTactilNotificacion() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    /// Lee el UID anterior priorizando la migración desde UserDefaults al Keychain.
    /// Si existe el valor en UserDefaults, lo migra al Keychain, lo borra de UserDefaults
    /// y lo devuelve. Si no existe en UserDefaults, lo lee directamente del Keychain.
    private func leerUidAnterior() -> String {
        if ProcessInfo.processInfo.arguments.contains("-resetTestState") {
            return ""
        }
        if let uidLocal = UserDefaults.standard.string(forKey: "uidAnterior"), !uidLocal.isEmpty {
            KeychainHelper.guardar(uidLocal, clave: "uidAnterior")
            UserDefaults.standard.removeObject(forKey: "uidAnterior")
            log.info("uidAnterior migrado de UserDefaults al Keychain")
            return uidLocal
        }
        return KeychainHelper.leer(clave: "uidAnterior") ?? ""
    }

    func feedbackTactilLigero() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // MARK: - Capturas de pantalla (Fastlane)

    func simularBotonEnCola() {
        if ModoDemo.activo {
            if n >= 0 {
                enCola = n
                nombreAlumno = Nombres.aleatorio()
            } else {
                enCola = 0
                nombreAlumno = ""
            }
            n -= 1
        }
    }

    // MARK: - Tokens de autenticación

   /// Forzar la renovación de los tokens de App Check y Auth contra el servidor.
   /// Tras días de inactividad pueden estar caducados; forzamos la renovación para que
   /// las siguientes peticiones no fallen con un token expirado y no sea necesario
   /// cerrar y reabrir la app.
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
}

// MARK: - Tipo de alerta

enum AlertaAula: Identifiable {
    case errorConexion
    case confirmarBorrado(codigo: String)
    case conectarOtraAula
    case etiquetarAula
    case tiempoEspera
    case menuAcciones

    var id: String {
        switch self {
        case .errorConexion: return "errorConexion"
        case .confirmarBorrado: return "confirmarBorrado"
        case .conectarOtraAula: return "conectarOtraAula"
        case .etiquetarAula: return "etiquetarAula"
        case .tiempoEspera: return "tiempoEspera"
        case .menuAcciones: return "menuAcciones"
        }
    }
}
