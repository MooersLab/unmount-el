![Version](https://img.shields.io/static/v1?label=unmount-el&message=0.1.0&color=brightcolor)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](https://www.gnu.org/licenses/gpl-3.0)
[![test](https://github.com/MooersLab/unmount-el/actions/workflows/test.yml/badge.svg)](https://github.com/MooersLab/unmount-el/actions/workflows/test.yml)

# unmount-el

List, eject, and unmount the external drives on your Mac without leaving Emacs.

The package `unmount` reads the volumes that macOS mounts under `/Volumes`, keeps only the external hard drives, USB sticks, SD cards, and mounted disk images, and lets you eject or unmount one drive, several drives, or all of them.
The boot volume and internal volumes never appear in the list, so you cannot eject them by accident.

Think of it as the eject buttons in the Finder sidebar, gathered into one Emacs buffer.

## Requirements

- macOS, which supplies the `diskutil` program.
- GNU Emacs 27.1 or newer.

The package has no dependencies outside Emacs.

## Installation

### From MELPA

After the package is accepted into MELPA, install it with `M-x package-install RET unmount RET`, or with `use-package`.

```elisp
(use-package unmount
  :ensure t
  :commands (unmount-list-drives unmount-eject unmount-unmount
             unmount-eject-all unmount-unmount-all))
```

### From GitHub with use-package and package-vc

Emacs 30 and newer let `use-package` install a package straight from its Git repository with the `:vc` keyword.
This example installs the newest commit, binds keys, and turns off the confirmation prompt.

```elisp
(use-package unmount
  :vc (:url "https://github.com/MooersLab/unmount-el"
       :rev :newest)
  :commands (unmount-list-drives unmount-eject unmount-unmount
             unmount-eject-all unmount-unmount-all)
  :bind (("C-c u l" . unmount-list-drives)
         ("C-c u e" . unmount-eject)
         ("C-c u E" . unmount-eject-all)
         ("C-c u u" . unmount-unmount)
         ("C-c u U" . unmount-unmount-all))
  :custom
  (unmount-confirm t)
  (unmount-include-disk-images t)
  (unmount-force nil))
```

To pin a release instead of the newest commit, replace `:rev :newest` with a tag such as `:rev "v0.1.0"`.
Run `M-x package-vc-upgrade RET unmount RET` to pull later changes.

Emacs 29 has `package-vc-install` but not the `:vc` keyword.
Install the package once with the command below, and then use the MELPA style `use-package` form without `:ensure`.

```elisp
(unless (package-installed-p 'unmount)
  (package-vc-install "https://github.com/MooersLab/unmount-el"))
```

### From GitHub with straight.el

First install straight.el with the bootstrap code from its [README](https://github.com/radian-software/straight.el#getting-started).
Then install the package with `straight-use-package`.

```elisp
(straight-use-package
 '(unmount :type git :host github :repo "MooersLab/unmount-el"))
```

### From GitHub with use-package and straight.el

If you use straight.el as the back end for `use-package`, give the recipe to the `:straight` keyword.

```elisp
(straight-use-package 'use-package)

(use-package unmount
  :straight (unmount :type git
                     :host github
                     :repo "MooersLab/unmount-el"
                     :files ("unmount.el"))
  :commands (unmount-list-drives unmount-eject unmount-unmount
             unmount-eject-all unmount-unmount-all)
  :bind (("C-c u l" . unmount-list-drives)
         ("C-c u e" . unmount-eject)
         ("C-c u E" . unmount-eject-all)
         ("C-c u u" . unmount-unmount)
         ("C-c u U" . unmount-unmount-all))
  :custom
  (unmount-confirm t)
  (unmount-include-disk-images t)
  (unmount-force nil))
```

If you set `straight-use-package-by-default` to `t`, you can write `:straight (:host github :repo "MooersLab/unmount-el")` instead of the full recipe.
Run `M-x straight-pull-package RET unmount RET` and then `M-x straight-rebuild-package RET unmount RET` to update the package.

### By hand

Clone the repository and add it to your `load-path`.

```bash
git clone https://github.com/MooersLab/unmount-el.git ~/6112MooersLabGitHubLabRepos/unmount-el
```

```elisp
(add-to-list 'load-path "~/6112MooersLabGitHubLabRepos/unmount-el")
(require 'unmount)
```

### Optional key bindings

```elisp
(global-set-key (kbd "C-c u l") #'unmount-list-drives)
(global-set-key (kbd "C-c u e") #'unmount-eject)
(global-set-key (kbd "C-c u E") #'unmount-eject-all)
```

## Usage

### Commands

| Command                    | What it does                                                    |
|----------------------------|-----------------------------------------------------------------|
| `M-x unmount-list-drives`  | Show the external drives in a table buffer.                     |
| `M-x unmount-eject`        | Eject one or more drives chosen with completion.                |
| `M-x unmount-unmount`      | Unmount one or more drives chosen with completion.              |
| `M-x unmount-eject-all`    | Eject every external drive.                                     |
| `M-x unmount-unmount-all`  | Unmount every external drive.                                   |

`unmount-eject` and `unmount-unmount` use `completing-read-multiple`.
Type a comma between names to choose more than one drive.
Each candidate shows the volume name, the device identifier, and the size, for example `Backup (disk4s2, 2.0 TB)`.

### The table buffer

`M-x unmount-list-drives` opens the buffer `*Unmount Drives*`.

```
  Name          Device      Size  File system   Bus     Mount point
* Backup        disk4s2   2.0 TB  ExFAT         USB     /Volumes/Backup
  CAMERA        disk5s1    64 GB  MS-DOS FAT32  SD      /Volumes/CAMERA
```

| Key   | Action                                                       |
|-------|--------------------------------------------------------------|
| `m`   | Mark the drive on this line.                                 |
| `u`   | Unmark the drive on this line.                               |
| `e`   | Eject the marked drives, or the drive at point if none are marked. |
| `k`   | Unmount the marked drives, or the drive at point if none are marked. |
| `E`   | Eject every drive in the table.                              |
| `K`   | Unmount every drive in the table.                            |
| `RET` | Open the drive in Dired.                                     |
| `g`   | Refresh the table.                                           |
| `S`   | Sort by the column at point.                                 |
| `q`   | Quit the window.                                             |

The table refreshes itself after every eject or unmount.

### Eject compared with unmount

Ejecting acts on the whole physical disk.
If a USB drive holds two partitions, ejecting either one ejects both, and macOS then lets you pull the cable.
The package sends one `diskutil eject` per physical disk, even when you choose several partitions on the same disk.

Unmounting acts on one volume.
The disk stays attached, and the other partitions on it stay mounted.
You can mount the volume again with Disk Utility or with `diskutil mount`.

### From Lisp

The function `unmount-drives` returns a list of `unmount-drive` structures, which you can use in your own code.

```elisp
(mapcar #'unmount-drive-mount-point (unmount-drives))
;; => ("/Volumes/Backup" "/Volumes/CAMERA")
```

## Customization

Run `M-x customize-group RET unmount RET`, or set the options in your init file.

| Option                         | Default        | Meaning                                                        |
|--------------------------------|----------------|----------------------------------------------------------------|
| `unmount-confirm`              | `t`            | Ask before ejecting or unmounting.                             |
| `unmount-force`                | `nil`          | Pass `force` to `diskutil unmount` so that open files do not block it. Use with care because unsaved data can be lost. |
| `unmount-include-disk-images`  | `t`            | Treat mounted `.dmg` disk images as external devices.          |
| `unmount-diskutil-program`     | `"diskutil"`   | Name or path of the `diskutil` program.                        |
| `unmount-volumes-directory`    | `"/Volumes"`   | Directory where macOS mounts volumes.                          |

## How the package decides that a drive is external

For each entry under `/Volumes`, the package does the following.

1. It skips the entry if it is a link to `/`, which is how the boot volume appears.
2. It runs `diskutil info -plist` on the entry and parses the XML property list with the built in `xml.el`.
3. It keeps the volume if diskutil reports that the disk is not internal, that the media is removable, or that the media is ejectable.
4. It keeps a disk image only when `unmount-include-disk-images` is non-nil.

Network shares (SMB, AFP, NFS) also mount under `/Volumes`, but `diskutil` does not manage them, so the package leaves them out.
Use `umount` in a shell, or the Finder, to disconnect a network share.

## Running the tests

The tests never touch a real disk.
They replace every call to `diskutil` with a fake that returns canned property lists, so they run on Linux and Windows as well as macOS.

```bash
make            # byte-compile, checkdoc, and the ERT tests
make test       # the ERT tests only
make compile    # byte-compile with warnings treated as errors
make checkdoc   # check the documentation strings
make lint       # run package-lint (downloads it from MELPA once)
make clean      # remove compiled files and the package-lint cache
```

Set `EMACS` to test with a different Emacs, for example `make test EMACS=/Applications/Emacs.app/Contents/MacOS/Emacs`.

The GitHub Actions workflow in `.github/workflows/test.yml` runs the same targets on Emacs 27.1, 28.2, 29.4, 30.1, and the development snapshot.

## Submitting to MELPA

1. Push this repository to `https://github.com/MooersLab/unmount-el`.
2. Fork [melpa/melpa](https://github.com/melpa/melpa) and copy `recipes/unmount` into its `recipes` folder.
3. Build and install the package locally with `make recipes/unmount` and `make sandbox INSTALL=unmount` in the MELPA checkout.
4. Open a pull request against MELPA and fill out its checklist.

## Update history

| Version | Date        | Changes                                                                                  |
|---------|-------------|------------------------------------------------------------------------------------------|
| 0.1.0   | 2026-12-09  | First release. Listing, ejecting, and unmounting of external drives, table buffer, tests. |

See [CHANGELOG.md](CHANGELOG.md) for details.

## Contributing

Bug reports and pull requests are welcome on the [issue tracker](https://github.com/MooersLab/unmount-el/issues).
Please run `make` before you open a pull request.

## License

This package is free software under the [GNU General Public License, version 3](LICENSE) or any later version.

## Author

Blaine Mooers, Department of Biochemistry and Physiology, University of Oklahoma Health Campus, Oklahoma City, Oklahoma.
Email: blaine-mooers@ou.edu

## Funding

- NIH: R01 CA242845
- NIH: R01 AI088011
- NIH: P30 CA225520 (PI: R. Mannel)
- NIH: P20 GM103640 and P30 GM145423 (PI: A. West)
