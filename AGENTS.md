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

```bash
# Compilar la app del alumno (simulador)
xcodebuild -workspace TurnoClase.xcworkspace \
           -scheme TurnoClase \
           -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
           build

# Compilar la app del profesor (simulador)
xcodebuild -workspace TurnoClase.xcworkspace \
           -scheme TurnoClaseProfesor \
           -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
           build

# Ejecutar tests UI
xcodebuild -workspace TurnoClase.xcworkspace \
           -scheme TurnoClase \
           -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
           test

# Generar strings de localización (desde TurnoClaseProfesor/)
swift genstrings.swift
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
