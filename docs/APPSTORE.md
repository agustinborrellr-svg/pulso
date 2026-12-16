# Pulse en la App Store: qué hay preparado y qué falta

Estado del 16-dic-2026. La app está lista por código para subirla. No se ha subido: faltan los pasos de la cuenta (abajo).

## Lo que ya está hecho en la app

| Requisito | Dónde |
|---|---|
| Manifiesto de privacidad (app y widget): sin rastreo ni datos recogidos; UserDefaults CA92.1 / 1C8F.1 y FileTimestamp C617.1 | `App/Resources/PrivacyInfo.xcprivacy`, `Widgets/PrivacyInfo.xcprivacy` |
| Textos de permiso exactos (Bluetooth, Salud lectura/escritura, Movimiento, AlarmKit) | `App/Resources/Info.plist` |
| Cifrado: `ITSAppUsesNonExemptEncryption = NO` (no pregunta por exportación al subir) | `Info.plist` |
| Solo iPhone, vertical, arm64 + bluetooth-le; pantalla de arranque oscura | `project.yml`, `Info.plist` |
| Icono 1024 sin transparencia | `Assets.xcassets/AppIcon.appiconset/icon-1024.png` |
| **Versión de tienda** (`APPSTORE`): sin Laboratorio ni los 7 toques en Versión (2.3.1, funciones ocultas), sin ECG (necesitaría aval médico, 1.4.1) y sin pedir ECG a Salud | `AppMode.storeBuild` |
| **Modo de prueba** para el revisor: 5 semanas de datos simulados en `Pulso-demo.sqlite`, una base aparte. La pulsera queda quieta, no se confirma nada, no hay copias, alarmas, avisos, widget ni exportación a Salud con esos datos, y al salir vuelven los reales tal cual | Bienvenida → «Probar con datos de ejemplo», Tú → Acerca de; `AppModel+Demo.swift` |
| Privacidad dentro de la app, aviso «No es un dispositivo médico» y enlace de soporte (se ve en cuanto exista la URL) | Tú → Acerca de → Privacidad; `App/Model/AppInfo.swift` |
| Errores en castellano normal, SpO₂ sin exportar a Salud, ECG sin términos de diagnóstico, nombre de la otra marca fuera de los textos | — |
| Compilación, firma y subida a TestFlight desde CI | `.github/workflows/appstore.yml` (manual) |

## Lo que solo puede hacer Gus

1. **Apple Developer Program** (99 €/año) a tu nombre.
2. En developer.apple.com → Identifiers:
   - `es.gusborrell.pulso` con HealthKit, App Groups (`group.es.gusborrell.pulso`) y Time Sensitive Notifications;
   - `es.gusborrell.pulso.widgets` con App Groups.
   El bundle id ya está ligado a los datos: no lo cambies.
3. **Clave de App Store Connect** (Users and Access → Integrations → App Store Connect API, rol *Admin*, que hace falta para firmar desde CI). Mete estos secretos en GitHub (Settings → Secrets and variables → Actions):
   - `APPLE_TEAM_ID`
   - `ASC_KEY_ID`
   - `ASC_ISSUER_ID`
   - `ASC_KEY_P8_BASE64`: el .p8 en base64; en PowerShell, `[Convert]::ToBase64String([IO.File]::ReadAllBytes("AuthKey_XXXX.p8"))`.
4. **Publicar la política de privacidad** en una web (el texto está en `docs/legal/privacidad.md`) y poner un contacto de soporte. Luego rellena las dos URL en `App/Model/AppInfo.swift`.
5. **Nombre libre** en App Store Connect («Pulse» casi seguro está cogido). El nombre de la pantalla de inicio puede seguir siendo Pulse.
6. **Revisión legal**: la pulsera es de otra marca y se usa por ingeniería inversa. Esto puede chocar con la guía 5.2 (propiedad intelectual) y con la marca. El repositorio es público y el README la nombra: hazlo privado antes de enviar.
7. Grabar un **vídeo** emparejando la pulsera y usando la app. Se adjunta en las notas para el revisor.

Luego, en Actions → «Pulse para la App Store» → Run workflow, marca «Subir a App Store Connect». La build aparece en TestFlight en unos 15 minutos. Sin secretos, el mismo flujo solo comprueba que la versión de tienda compila.

## Ficha (borrador)

- **Categoría:** Salud y forma física (secundaria: Estilo de vida).
- **Subtítulo** (30 caracteres): «Sueño, recarga y esfuerzo».
- **Palabras clave** (100 caracteres): `sueño,vfc,frecuencia cardiaca,recuperación,esfuerzo,estrés,pulsera,entreno,hrv,salud,descanso`.
- **Texto promocional:** «Tu pulsera, sin la nube. Todo se calcula en tu iPhone y cada fórmula está a la vista.»
- **Descripción:**

  > Pulse se conecta por Bluetooth a tu pulsera compatible y convierte sus datos por segundo en lo que importa cada mañana: cuánto has recargado, cómo has dormido y cuánto esfuerzo te conviene hoy.
  >
  > • Recarga, sueño con fases, esfuerzo y estrés, calculados en tu iPhone.
  > • Monitor de salud: VFC, pulso en reposo, respiración y temperatura frente a tu normal.
  > • Despertador inteligente que vibra en la pulsera en sueño ligero.
  > • Entrenos en directo con zonas, intervalos y voz; respiración guiada.
  > • Tendencias, comportamientos que te afectan y edad de tu ritmo de vida.
  > • Apple Salud en los dos sentidos, widgets y Live Activity.
  >
  > Sin cuentas ni servidores: tus datos no salen del iPhone salvo que los exportes tú. Cada métrica explica cómo se calcula.
  >
  > Necesitas una pulsera compatible. Si aún no la tienes, prueba la app con datos de ejemplo.
  >
  > Pulse no es un dispositivo médico: sus métricas son estimaciones de bienestar.

- **Clasificación por edad:** cuestionario con todo «No» → 4+ (no hay contenido médico de tratamiento, solo bienestar).
- **Privacidad de la app (etiquetas):** «No se recopilan datos». Strava y el webhook solo envían lo que pide el usuario, a su cuenta o a su dirección; el desarrollador no lo recibe.
- **Capturas:** las de CI salen en iPhone Pro (6,3"). La tienda exige 6,9" (1320 × 2868): lanza las capturas con un simulador Pro Max.

## Notas para el revisor (pegar en App Review Information)

> Pulse works with a Bluetooth heart-rate band that the reviewer will not have. To review every screen without one, tap «Probar con datos de ejemplo» on the first welcome screen (or later: Tú → Acerca de Pulse → Probar con datos de ejemplo). It opens five weeks of simulated data in a separate database; «Salir» on the banner returns to the empty app. A video of pairing a real band is attached.
>
> No account or login exists; all data stays on the device. Background modes: bluetooth-central (download from the band and the smart alarm), bluetooth-peripheral (optional heart-rate broadcast to gym equipment and other apps), audio (spoken workout coaching while the screen is locked), fetch (periodic sync). HealthKit is used to read workouts and vitals from other apps and to write heart rate, HRV, respiratory rate, sleep and workouts measured by the band.
>
> Pulse is a wellness app, not a medical device; this is stated in the app (Tú → Acerca de).

## Antes de cada envío

- [ ] `AppInfo.privacyPolicyURL` y `supportURL` rellenos.
- [ ] `MARKETING_VERSION` subido en `project.yml` (el número de build lo pone CI con la fecha).
- [ ] Flujo «Pulse para la App Store» en verde.
- [ ] Probado en TestFlight: modo de prueba, entrar y salir, y que tus datos reales siguen igual.
