#!/usr/bin/env bash

# Ejecutar siempre desde la carpeta de los dotfiles para que stow encuentre los paquetes
DOTFILES_DIR="$(cd "$(dirname "$(realpath "$0")")" && pwd)"
cd "$DOTFILES_DIR" || exit 1

NERD_FONTS_VERSION="v3.5.1"

# Pregunta si/no. Devuelve 0 si la respuesta es si.
ask() {
  while true; do
    read -rp "$1 (Yy/Nn): " yn
    case $yn in
      [Yy]* )
        echo ":: Installation started."
        echo
        return 0;;
      [Nn]* )
        echo
        return 1;;
      * )
        echo ":: Please answer yes or no.";;
    esac
  done
}

Stow() {
  if ! command -v "stow" >/dev/null 2>&1; then
    echo "Stow doesn't exist"
    echo ":: Install stow to continue"
    exit 1
  fi
}

Starship() {
  ask "Install starship?" || return

  if command -v "starship" >/dev/null 2>&1; then
    echo "starship existe"
  else
    curl -sS https://starship.rs/install.sh | sh
  fi
  mkdir -p ~/.config
  stow --adopt -vt ~/.config Starship
}

Fonts() {
  ask "Install fonts?" || return

  fonts=(
    #"CascadiaCode"
    #"FiraCode"
    #"Hack"
    #"Inconsolata"
    "JetBrainsMono"
    #"Meslo"
    #"Mononoki"
    #"RobotoMono"
    #"SourceCodePro"
    #"UbuntuMono"
  )

  sudo mkdir -p /usr/local/share/fonts/
  tmpdir="$(mktemp -d)"
  for font in "${fonts[@]}"; do
    if wget -q --show-progress -O "$tmpdir/$font.zip" \
        "https://github.com/ryanoasis/nerd-fonts/releases/download/$NERD_FONTS_VERSION/$font.zip"; then
      sudo unzip -o "$tmpdir/$font.zip" -d "/usr/local/share/fonts/$font/"
    else
      echo ":: Error downloading $font"
    fi
  done
  rm -rf "$tmpdir"
  fc-cache -f
}

Wallpapers() {
  ask "Install Wallpapers?" || return
  mkdir -p ~/.config
  stow --adopt -vt ~/.config Wallpapers
}

Bashrc() {
  ask "Install Bashrc?" || return

  # Copia de seguridad del .bashrc existente (si no es ya un enlace)
  if [ -f ~/.bashrc ] && [ ! -L ~/.bashrc ]; then
    mv ~/.bashrc ~/.bashrc.bkp
  fi
  stow --adopt -vt ~ Bashrc
}

Neovim() {
  ask "Install Neovim config?" || return
  mkdir -p ~/.config
  stow --adopt -vt ~/.config Neovim
}

Hyprland() {
  ask "Install Hyprland?" || return
  mkdir -p ~/.config/hypr/
  stow --adopt -vt ~/.config Hyprland
}

Waybar() {
  ask "Install Waybar?" || return
  mkdir -p ~/.config
  stow --adopt -vt ~/.config Waybar
}

Dunst() {
  ask "Install Dunst?" || return
  mkdir -p ~/.config
  stow --adopt -vt ~/.config Dunst
}

Sddm() {
  ask "Install Sddm?" || return
  echo "Not implemented yet"
}

Swappy() {
  ask "Install Swappy Screen shot tool?" || return
  mkdir -p ~/.config
  stow --adopt -vt ~/.config Swappy
}

Alacritty() {
  ask "Install Alacritty?" || return
  mkdir -p ~/.config
  stow --adopt -vt ~/.config Alacritty
}

Wofi() {
  ask "Install Wofi?" || return
  mkdir -p ~/.config
  stow --adopt -vt ~/.config Wofi
}

# KWIN_DRM_DEVICES con /dev/dri/cardN se rompe si cambia el orden en que el kernel
# numera las GPUs (pasa al activar el modo grafico de GRUB). Se sustituye cada cardN
# por un enlace estable creado por udev a partir de la direccion PCI de la GPU.
StableGpuNames() {
  local rules="/etc/udev/rules.d/61-kwin-gpus.rules" files=() f
  for f in /etc/environment /etc/environment.d/*.conf ~/.config/environment.d/*.conf; do
    [ -f "$f" ] && grep -q '^[[:space:]]*KWIN_DRM_DEVICES=.*/dev/dri/card[0-9]' "$f" && files+=("$f")
  done
  [ ${#files[@]} -eq 0 ] && return 0

  echo ":: KWIN_DRM_DEVICES uses /dev/dri/cardN, switching to stable GPU names"
  local value card pci name new_value rule_lines=""
  for f in "${files[@]}"; do
    value="$(grep -m1 '^[[:space:]]*KWIN_DRM_DEVICES=' "$f" | sed 's/^[^=]*=//; s/["'\'']//g')"
    new_value=""
    IFS=':' read -ra devs <<< "$value"
    for card in "${devs[@]}"; do
      if [[ "$card" =~ ^/dev/dri/(card[0-9]+)$ ]]; then
        if [ ! -e "/sys/class/drm/${BASH_REMATCH[1]}/device" ]; then
          echo ":: $card does not exist right now, so it can't be mapped to a GPU."
          echo ":: Fix KWIN_DRM_DEVICES in $f by hand before installing the grub theme."
          return 1
        fi
        pci="$(basename "$(readlink -f "/sys/class/drm/${BASH_REMATCH[1]}/device")")"
        name="gpu-${pci//[:.]/-}"
        rule_lines+="SUBSYSTEM==\"drm\", KERNEL==\"card[0-9]*\", KERNELS==\"$pci\", SYMLINK+=\"dri/$name\""$'\n'
        card="/dev/dri/$name"
      fi
      new_value+="${new_value:+:}$card"
    done
    sudo cp "$f" "$f.bkp"
    sudo sed -i "s|^\([[:space:]]*KWIN_DRM_DEVICES=\).*|\1$new_value|" "$f"
    echo ":: $f: KWIN_DRM_DEVICES=$new_value (backup: $f.bkp)"
  done

  { [ -f "$rules" ] && cat "$rules"; printf '%s' "$rule_lines"; } | sort -u | sudo tee "$rules.tmp" >/dev/null
  sudo mv "$rules.tmp" "$rules"
  sudo udevadm control --reload
  sudo udevadm trigger --subsystem-match=drm --action=change
  sudo udevadm settle
  ls -l /dev/dri/gpu-* || return 1
}

Grub() {
  ask " You will need sudo!!! Install grub theme?" || return

  # El tema se COPIA a /boot: GRUB lo lee antes de arrancar el sistema y no puede
  # seguir enlaces hacia /home (otro subvolumen/particion), asi que stow no sirve aqui.
  local theme_name="fierwatch"
  local grub_dir grub_mkconfig defaults="/etc/default/grub"

  if [ -d /boot/grub2 ] || command -v grub2-mkconfig >/dev/null 2>&1; then
    grub_dir="/boot/grub2"; grub_mkconfig="grub2-mkconfig"   # Fedora / Nobara
  else
    grub_dir="/boot/grub";  grub_mkconfig="grub-mkconfig"    # Debian / Arch
  fi
  local theme_dir="$grub_dir/themes/$theme_name"

  if [ ! -f "$defaults" ]; then
    echo ":: $defaults not found, aborting"
    return 1
  fi

  # Antes de tocar GRUB: que el escritorio no dependa del numero de las GPUs
  StableGpuNames || { echo ":: Grub theme NOT installed"; return 1; }

  sudo rm -rf "$theme_dir"
  sudo mkdir -p "$theme_dir"
  sudo cp -r "$DOTFILES_DIR/Grub/grubtheme/." "$theme_dir/"

  sudo cp "$defaults" "$defaults.bkp"
  set_grub_var() {
    if sudo grep -q "^$1=" "$defaults"; then
      sudo sed -i "s|^$1=.*|$1=\"$2\"|" "$defaults"
    else
      echo "$1=\"$2\"" | sudo tee -a "$defaults" >/dev/null
    fi
  }

  # Argumentos del kernel en uso que no estan en /etc/default/grub (p.ej. puestos con
  # grubby) se perderian al regenerar grub.cfg: se guardan en GRUB_CMDLINE_LINUX.
  local saved missing="" arg
  saved="$( . "$defaults"; echo " $GRUB_CMDLINE_LINUX $GRUB_CMDLINE_LINUX_DEFAULT " )"
  for arg in $(cat /proc/cmdline); do
    case "$arg" in
      BOOT_IMAGE=*|initrd=*|root=*|rootflags=*|ro|rw) continue;;
    esac
    [[ "$saved" == *" $arg "* ]] || missing+=" $arg"
  done
  if [ -n "$missing" ]; then
    echo ":: Keeping kernel arguments:$missing"
    local cmdline
    cmdline="$( . "$defaults"; echo "$GRUB_CMDLINE_LINUX" )"
    set_grub_var GRUB_CMDLINE_LINUX "$(echo "$cmdline$missing" | xargs)"
  fi

  set_grub_var GRUB_THEME "$theme_dir/theme.txt"
  set_grub_var GRUB_TERMINAL_OUTPUT "gfxterm"
  # auto: el modo preferido del firmware; forzar 1920x1080 falla en monitores de otra resolucion
  set_grub_var GRUB_GFXMODE "auto"

  sudo "$grub_mkconfig" -o "$grub_dir/grub.cfg"

  # En sistemas BLS (Fedora/Nobara) las entradas guardan sus propios argumentos
  if command -v grubby >/dev/null 2>&1; then
    local want
    want="$( . "$defaults"; echo "$GRUB_CMDLINE_LINUX $GRUB_CMDLINE_LINUX_DEFAULT" | xargs )"
    [ -n "$want" ] && sudo grubby --update-kernel=ALL --args="$want"
    sudo grubby --info=DEFAULT | grep '^args'
  fi
  echo ":: Grub theme installed in $theme_dir (backup: $defaults.bkp)"
  echo ":: Reboot to apply."
}

# Sin argumentos se ejecuta todo; con argumentos solo esas partes, p.ej: ./setup.sh Grub
if [ $# -gt 0 ]; then
  Stow
  for step in "$@"; do
    "$step"
  done
  exit
fi

Stow
Starship
Fonts
Wallpapers
Bashrc
Neovim
Hyprland
Waybar
Dunst
Swappy
Alacritty
Wofi
Grub
#Sddm
