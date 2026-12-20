# AGENTS.md — TurnoClase iOS

> **Fuente de verdad funcional:** el store `turnoclase-specs` vive en `../specs/` (`openspec store list`).
> Los specs de este repo son:
> - `../specs/openspec/specs/autenticacion-anonima/spec.md`
> - `../specs/openspec/specs/modelo-de-datos/spec.md`
> - `../specs/openspec/specs/generacion-de-codigos/spec.md` (proxy en el profesor)
> - `../specs/openspec/specs/gestion-de-aulas/spec.md`
> - `../specs/openspec/specs/cola-de-turnos/spec.md`
> - `../specs/openspec/specs/historial-de-aulas/spec.md`
>
> **La spec manda**: si el código y la spec difieren, primero se corrige la spec (o se crea una
> tarea de change) y después el código.

## Descripción del repositorio

Aplicación iOS de TurnoClase. Workspace compartido con tres proyectos Xcode:

- **`TurnoClase/`** — App del alumno (historial de aulas incluido).
- **`TurnoClaseProfesor/`** — App del profesor (manager del aula).
- **`TurnoClaseShared/`** — Librería compartida: `CirculoUI`, `Colores`, `KeychainHelper`, `ModoDividido`, `Nombres`, `OperadorOpcional`.

## Stack tecnológico

- **Lenguaje:** Swift
- **UI:** SwiftUI
- **Backend:** Firebase (Auth, Firestore, App Check, Cloud Functions)
- **Gestión de paquetes:** Swift Package Manager
- **Localización:** Inglés (`en`), Español (`es`), Euskera (`eu`)

## Estructura del repositorio

```
ios/
├── TurnoClase.xcworkspace/      # Workspace principal (abrir siempre éste)
├── TurnoClase/                  # App alumno
├── TurnoClaseProfesor/          # App profesor
└── TurnoClaseShared/            # Librería compartida
```

## Comandos habituales

Todos los comandos siguientes se ejecutan desde `ios/` y usan los simuladores `iPhone 17 Pro Alumno` e
`iPhone 17 Pro Profesor`. Sustituir sus nombres si no existen localmente (`xcrun simctl list devices available`).

```bash
# Compilar las apps (simulador)
xcodebuild -workspace TurnoClase.xcworkspace \
           -scheme TurnoClase \
           -destination 'platform=iOS Simulator,name=iPhone 17 Pro Alumno' \
           build
xcodebuild -workspace TurnoClase.xcworkspace \
           -scheme TurnoClaseProfesor \
           -destination 'platform=iOS Simulator,name=iPhone 17 Pro Profesor' \
           build

# Generar strings de localización (desde TurnoClaseProfesor/)
swift genstrings.swift
```

### Tests unitarios offline

No necesitan red, Firebase ni emuladores:

```bash
xcodebuild -workspace TurnoClase.xcworkspace \
           -scheme TurnoClase \
           -destination 'platform=iOS Simulator,name=iPhone 17 Pro Alumno' \
           -only-testing:TurnoClaseTests test
xcodebuild -workspace TurnoClase.xcworkspace \
           -scheme TurnoClaseProfesor \
           -destination 'platform=iOS Simulator,name=iPhone 17 Pro Profesor' \
           -only-testing:TurnoClaseProfesorTests test
xcodebuild -workspace TurnoClase.xcworkspace \
           -scheme TurnoClaseShared \
           -destination 'platform=iOS Simulator,name=iPhone 17 Pro Alumno' \
           -only-testing:TurnoClaseSharedTests test
```

### Feature tests de UI contra Firebase Emulator Suite

**Precondiciones**: dependencias de `backend/functions/` instaladas y emuladores arrancados desde `backend/`:

```bash
firebase emulators:start --only auth,firestore,functions
```

Los tests lanzan las apps con `-useEmulators` (Auth `9099`, Firestore `8080`, Functions `5001`) y
`-resetTestState`, sin activar el modo demo. App Check usa un proveedor local exclusivo de este flujo; nunca se
contacta con producción. Ejecutar desde `ios/`:

```bash
xcodebuild -workspace TurnoClase.xcworkspace \
           -scheme TurnoClase \
           -destination 'platform=iOS Simulator,name=iPhone 17 Pro Alumno' \
           -only-testing:TurnoClaseUITests/AlumnoFeatureTest test
xcodebuild -workspace TurnoClase.xcworkspace \
           -scheme TurnoClaseProfesor \
           -destination 'platform=iOS Simulator,name=iPhone 17 Pro Profesor' \
           -only-testing:TurnoClaseProfesorUITests/ProfesorFeatureTest test
```

### Capturas en modo demo

`setupSnapshot(app)` activa `-demoMode`: datos de muestra, sin red ni emuladores y sin mezclarse con los tests
auténticos. Las imágenes se guardan como adjuntos del `.xcresult` que indica `xcodebuild`.

```bash
xcodebuild -workspace TurnoClase.xcworkspace \
           -scheme TurnoClase \
           -destination 'platform=iOS Simulator,name=iPhone 17 Pro Alumno' \
           -only-testing:TurnoClaseUITests/TurnoClaseUITests/testFastlaneSnapshots test
xcodebuild -workspace TurnoClase.xcworkspace \
           -scheme TurnoClaseProfesor \
           -destination 'platform=iOS Simulator,name=iPhone 17 Pro Profesor' \
           -only-testing:TurnoClaseProfesorUITests/TurnoClaseProfesorUITests/testFastlaneSnapshots test
```

## Convenciones

- Patrón MVVM: vistas SwiftUI (`*View.swift`) + ViewModels (`@Observable` / `ObservableObject`).
- El código compartido entre las dos apps va en `TurnoClaseShared`.
- Las cadenas localizables van en `Localizable.strings` (`Base`, `es`, `eu`).
- Los recursos de Firebase (`GoogleService-Info.plist`) están incluidos en cada target; no regenerarlos sin motivo.
- No modificar `Package.resolved` manualmente; dejar que Xcode lo resuelva.

## Commits

- Mensaje en español, en imperativo y conciso.
- Un commit por característica o cambio cohesionado.
- No incluir `xcuserstate`, `DerivedData/` ni ficheros de usuario Xcode.
- **Antes de hacer el commit**, verificar que compila (`xcodebuild ... build`).

## Consideraciones para agentes

- Abrir siempre `TurnoClase.xcworkspace`, no los `.xcodeproj` individuales.
- Al modificar `TurnoClaseShared`, verificar la compatibilidad con los dos targets.
- Los certificados y perfiles de aprovisionamiento residen en el repositorio `private/`; referenciarlos solo por ruta, nunca su contenido.
- Al modificar el código que implementa un spec de este repo, sincronizar la spec y el código en el mismo commit.
