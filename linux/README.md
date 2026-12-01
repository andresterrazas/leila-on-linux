# Leila en Linux (Proton)

Leila corre en Linux a través de Proton: el motor sigue siendo el `victory.exe` de Windows, compilado en
Linux con `cargo-xwin`, y Proton (vkd3d-proton, DXVK y dxvk-nvapi) lo ejecuta. `leila.sh` hace lo que el
launcher de Windows: escribe los ajustes gráficos en `settings.xml`, precarga los shaders, pone las
opciones del motor y abre el juego.

Probado y ajustado para: **Ryzen 5 5600X, RTX 4060 8 GB, 16 GB de RAM, Bazzite (Fedora, Btrfs)** con el
driver propietario de NVIDIA y Proton Experimental.

## Qué cambia respecto a Leila en Windows

Parches del motor (en `engine/patches`, a partir del 0157):

- **0157, correr bajo Proton.** Portado de oreo1298/VIctory-NVIDIA-Proton:
  - Detecta Wine y lee rutas de Unix como `Z:`.
  - Reconoce la GPU real: sin NVAPI, DXVK hace pasar una NVIDIA por AMD y el motor tomaba los caminos de
    AMD y RDNA.
  - Arma en código las root signatures de los shaders auxiliares, porque el `d3dcompiler_47` de Wine
    ignora `[RootSignature]`.
- **0158, hilos de pipelines.** Los hilos que crean pipelines reservan 1 GiB de pila. vkd3d-proton
  desbordaba los 2 MiB por defecto y, bajo Wine, el hilo se quedaba colgado: la cola se congelaba en
  ~1,800 pipelines y el mundo se veía negro. Además, bajo Wine esos hilos ya no van a la prioridad
  mínima, que en Linux puede volverse `nice 19` y los dejaba sin CPU.

`leila.sh`:

- **Compilador de shaders de Microsoft.** Pone el `d3dcompiler_47.dll` de Microsoft junto a
  `victory.exe` (lo saca, una sola vez, del zip de VS Code para Windows del servidor de Microsoft). El de
  Wine no tiene `InterlockedOr` ni `isnan`, y sin esas funciones se descartaban todos los draws
  indirectos.
- **Caché de vkd3d-proton.** La pone en una carpeta que sí existe (`~/.local/share/leila/cache/vkd3d`).
  Sin ella, cada pipeline se volvía a convertir dentro del juego.
- **Caché del driver de NVIDIA.** La sube a 12 GB y desactiva su limpieza.
- **Valores por defecto para 16 GB de RAM y 8 GB de VRAM:** perfil Series S, preset `low` (el límite es
  la CPU), Smooth Motion activado y GameMode.
- **Avisos antes de arrancar:** te avisa si systemd-oomd está activo, si falta swap o si
  `vm.max_map_count` es bajo.

## 1. Preparar Bazzite (una vez)

```bash
# swap: el juego usa 10-16 GB de memoria de consola; con 16 GB de RAM hace falta swap
sudo btrfs subvolume create /var/swap
sudo btrfs filesystem mkswapfile --size 16g /var/swap/swapfile
sudo semanage fcontext -a -t swapfile_t '/var/swap(/.*)?'
sudo restorecon -RF /var/swap
sudo swapon /var/swap/swapfile
echo '/var/swap/swapfile none swap defaults,nofail 0 0' | sudo tee -a /etc/fstab

# mapeos de memoria
echo 'vm.max_map_count=2147483642' | sudo tee /etc/sysctl.d/99-maxmap.conf
sudo sysctl -w vm.max_map_count=2147483642
```

Antes de cada sesión de juego: `sudo systemctl stop systemd-oomd`. Bazzite lo vuelve a activar al
reiniciar. Si no lo detienes, puede cerrar el juego cuando la memoria está alta aunque todavía quede
swap.

En la BIOS: **Above 4G Decoding** y **Re-Size BAR** en *Enabled*, y CSM desactivado. Compruébalo con
`nvidia-smi -q | grep -A3 -i bar1`: debe decir 8192 MiB.

## 2. Compilar (en una distrobox)

```bash
distrobox create -n victory-build -i archlinux:latest
distrobox enter victory-build
sudo pacman -Syu --needed rustup clang lld git base-devel python
rustup default stable
cargo install cargo-xwin --locked

git clone https://github.com/andresterrazas/leila-on-linux ~/leila-on-linux
cd ~/leila-on-linux
engine/build-linux.sh --install
exit
```

Esto deja el motor en `~/.local/share/leila/engine` y `leila.sh` en `~/.local/share/leila`. La primera
compilación descarga el CRT y el SDK de Windows de Microsoft y tarda varios minutos. Para actualizar, haz
`git pull` y vuelve a correr `engine/build-linux.sh --install`.

## 3. Configurar

```bash
mkdir -p ~/.config/leila
cp ~/.local/share/leila/leila.conf.example ~/.config/leila/leila.conf
```

Edita `GAME_DIR` para que apunte a la carpeta donde está `game_scarlett_master.exe`. Lo demás ya viene
ajustado para la 4060, el 5600X y los 16 GB. Cada opción está explicada en el archivo.

## 4. Steam

1. *Agregar un juego → Agregar un juego que no es de Steam →* `~/.local/share/leila/engine/victory.exe`.
2. *Propiedades → Compatibilidad*: fuerza **Proton Experimental** (o GE-Proton).
3. *Opciones de lanzamiento*:

   ```
   /var/home/TU_USUARIO/.local/share/leila/leila.sh -- %command%
   ```

La primera vez precarga los shaders antes de abrir el juego (verás una notificación) y puede tardar
bastante. Después solo se repite cuando una actualización cambia el traductor de shaders. Para forzar
una precarga, agrega `--preload` antes del `--`.

## Logs

En `~/.local/share/leila/logs`:

- `leila-*.log`: lo que hizo `leila.sh` y las opciones que usó.
- `preload-*.log`: la precarga.
- `game-*.log`: el log del motor. Es el que sirve para diagnosticar.

## Qué esperar

El juego está limitado por la CPU. En Windows, una PC parecida (i5-14400F, RTX 2060 SUPER, 16 GB) da
8–15 fps. Bajo Proton hay que sumar el costo de Wine. El siguiente paso para mejorar los fps es un
`wineserver` parcheado (el árbol de vistas de cool_fox), que todavía no está incluido.
