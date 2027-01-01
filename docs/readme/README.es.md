<div align="center">
  <a href="https://github.com/jinzer0/GPUNotch/releases/latest">
    <img src="../images/app-icon.png" width="112" height="112" alt="Icono de GPUNotch">
  </a>
  <h1>GPUNotch</h1>
  <p><a href="../../README.md">English</a> · <a href="README.ko.md">한국어</a> · <a href="README.ja.md">日本語</a> · <a href="README.zh-Hans.md">简体中文</a> · <strong>Español</strong></p>
  <p>Supervisa GPU NVIDIA remotas desde la muesca y la barra de menús de tu Mac.</p>
  <p>
    <img src="https://img.shields.io/badge/macOS-14%2B-black?style=flat&amp;logo=apple" alt="macOS 14+">
    <a href="#compilar-desde-el-código-fuente"><img src="https://img.shields.io/badge/Swift-6-F05138?style=flat&amp;logo=swift&amp;logoColor=white" alt="Swift 6"></a>
    <a href="https://github.com/jinzer0/GPUNotch/releases/latest"><img src="https://img.shields.io/github/v/release/jinzer0/GPUNotch?style=flat&amp;label=release&amp;logo=github&amp;color=2e7d32" alt="Latest GitHub release"></a>
    <a href="https://github.com/jinzer0/homebrew-tap/blob/main/Casks/gpunotch.rb"><img src="https://img.shields.io/badge/Homebrew-Cask-FBB040?style=flat&amp;logo=homebrew&amp;logoColor=white" alt="Homebrew Cask"></a>
    <a href="https://github.com/jinzer0/GPUNotch/actions/workflows/macos-validation.yml"><img src="https://github.com/jinzer0/GPUNotch/actions/workflows/macos-validation.yml/badge.svg?branch=main" alt="Intel macOS validation"></a>
  </p>
  <p><a href="#instalación">Instalación</a> · <a href="#funciones">Funciones</a> · <a href="#añadir-un-servidor">Añadir un servidor</a></p>
</div>

<p align="center">
  <img src="../images/notch-summary.png" width="156" height="57" alt="Resumen de GPU inactivas en la muesca">
</p>

<p align="center">
  <img src="../images/dashboard.png" width="420" height="549" alt="Panel de GPUNotch con el estado del servidor y las métricas de GPU">
</p>

## Instalación

### DMG

1. Descarga `GPUNotch-<versión>-macOS-universal.dmg`. [Última versión](https://github.com/jinzer0/GPUNotch/releases/latest)
2. Abre el DMG y arrastra **GPUNotch** al acceso directo **Applications**.
3. Abre GPUNotch desde la carpeta **Aplicaciones** y haz clic en el icono del chip en la barra de menús.

El DMG contiene una aplicación notarizada por Apple. Si descargas el ZIP universal de la misma versión, descomprímelo y mueve `GPUNotch.app` a **Aplicaciones**.

### Homebrew

```sh
brew install --cask jinzer0/tap/gpunotch
```

Para actualizar, ejecuta `brew upgrade --cask jinzer0/tap/gpunotch`.

## Requisitos

- **Mac** con macOS 14 Sonoma o posterior. Compatible con Apple Silicon e Intel.
- **Servidor** Linux con los controladores de NVIDIA y `nvidia-smi`. Basta una cuenta de usuario con acceso mediante SSH para consultar el estado de las GPU.

## Funciones

- Consulta el estado de conexión de varios servidores SSH y el número de GPU inactivas en un solo panel.
- Revisa el uso, la VRAM, la temperatura y el consumo de cada GPU, junto con el propietario, el PID y el nombre de sus procesos de cómputo.
- Recibe notificaciones de macOS cuando una GPU pasa a estar inactiva o cuando se confirma que un proceso remoto de GPU ha terminado.

En el modo **Automatic**, al acercar el puntero a la muesca aparece un resumen de las GPU inactivas. Coloca el puntero sobre el recorte de la cámara para abrir el panel.

## Añadir un servidor

1. En Terminal, ejecuta `ssh gpu-lab` y sustituye `gpu-lab` por tu alias SSH o por `user@host`. La primera vez que te conectes, compara la huella de la clave del servidor con la que te dé su administrador.
2. Comprueba que puedes ejecutar `nvidia-smi` de forma remota sin introducir datos de forma interactiva.

   ```sh
   ssh -o BatchMode=yes -o StrictHostKeyChecking=yes gpu-lab 'nvidia-smi'
   ```

3. En el panel, selecciona **Add server**. Rellena **Name**, **SSH host** y **Refresh interval (seconds)**, y selecciona **Save server**. El intervalo predeterminado es de 5 segundos y se puede ajustar entre 2 y 300 segundos.

Configura el usuario, el puerto, la clave privada o el servidor de salto en `~/.ssh/config` y usa el alias correspondiente en **SSH host**. GPUNotch utiliza OpenSSH del sistema, tus claves y agente SSH, y `known_hosts`. Si la clave tiene una frase de contraseña, cárgala en el agente SSH desde Terminal.

## Preguntas frecuentes

### ¿Funciona en un Mac sin muesca?

Haz clic en el icono de GPUNotch en la barra de menús para abrir el panel. En un Mac con muesca también puedes elegir **Preferences → Presentation → Menu Bar** para usar solo la barra de menús.

### ¿Cómo recibo notificaciones cuando se libera una GPU o termina un proceso mío?

Permite las notificaciones en **Preferences → Notifications → Enable notifications**. **GPU becomes idle** avisa cuando una GPU pasa a tener un uso del 5 % o menos y ningún proceso de cómputo. **GPU process exits** avisa cuando se confirma que un proceso remoto ha terminado. Para recibir avisos solo de un usuario, introduce su nombre de usuario remoto en **Process owner**, respetando mayúsculas y minúsculas.

### ¿Qué pasa si se pierde la conexión o faltan datos de un proceso?

Si SSH falla temporalmente, los últimos valores se marcan como desactualizados. El propietario y el estado de salida de los procesos de GPU se muestran según lo que la cuenta remota pueda comprobar con `ps`.

## Compilar desde el código fuente

Instala Xcode o Command Line Tools con Swift 6 o posterior y ejecuta estos comandos desde el repositorio.

```sh
./scripts/package-macos.sh
open dist/GPUNotch.app
```

Ejecuta `swift test` para las pruebas.
