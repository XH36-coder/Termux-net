# Termux Net Monitor

Proyek sederhana untuk memantau **koneksi internet HP**, **memori**, **penyimpanan**, dan (opsional) **baterai** di Termux.

## Fitur

- Banner **animasi status internet** di bagian paling atas (ONLINE/OFFLINE/CHECKING)
- Cek koneksi internet (ping + HTTP check)
- Tampilkan IP lokal dan gateway
- Pantau RAM (total/terpakai/sisa) dari `/proc/meminfo`
- Pantau penyimpanan (`df -h`)
- Pantau baterai jika `termux-api` tersedia (`termux-battery-status`)
- Mode sekali jalan atau mode pantau terus-menerus
- Simpan log ke file
- Opsi notifikasi Termux saat koneksi putus/tersambung kembali

## Struktur

```text
termux-net-monitor/
├── monitor.sh      # Script utama
├── install.sh      # Setup dependensi & permission
└── README.md
```

## Persyaratan

- Termux
- Paket dasar: `bash`, `coreutils`, `iproute2`, `curl` (opsional tapi disarankan), `ping`

Opsional (untuk info baterai/notifikasi):
- Aplikasi **Termux:API** dari F-Droid
- Paket `termux-api`

## Instalasi

```bash
cd termux-net-monitor
chmod +x install.sh monitor.sh
./install.sh
```

Atau manual:

```bash
pkg update
pkg install -y iproute2 curl termux-api
chmod +x monitor.sh
```

## Cara Pakai

### Cek sekali

```bash
./monitor.sh
```

### Mode pantau (loop)

```bash
./monitor.sh --watch
```

Default interval 5 detik. Ubah interval:

```bash
./monitor.sh --watch --interval 10
```

### Simpan log

```bash
./monitor.sh --watch --interval 10 --log monitor.log
```

### Aktifkan notifikasi saat status internet berubah

```bash
./monitor.sh --watch --notify
```

> Notifikasi membutuhkan paket `termux-api` dan aplikasi Termux:API.

### Bantuan

```bash
./monitor.sh --help
```

## Variabel Environment (opsional)

- `PING_HOST` : host untuk tes ping (default: `8.8.8.8`)
- `HTTP_CHECK_URL` : URL untuk tes HTTP (default: `https://connectivitycheck.gstatic.com/generate_204`)
- `TIMEOUT_SEC` : timeout per cek (default: `3`)

Contoh:

```bash
PING_HOST=1.1.1.1 HTTP_CHECK_URL=https://example.com ./monitor.sh --watch
```

## Contoh Output

```text
=== Termux Net Monitor ===
Waktu        : 2026-12-08 11:49:00
Internet     : TERHUBUNG (ping 23 ms, HTTP 204)
IP Lokal     : 192.168.1.10
Gateway      : 192.168.1.1
RAM          : 1.8G / 5.5G terpakai (33%) | sisa 3.7G
Penyimpanan  : 42G / 110G terpakai (38%) pada /storage/emulated
Baterai      : 78% (discharging)
```

## Catatan

- Jika `curl` tidak tersedia, script akan memakai cek ping saja.
- Jika `termux-battery-status` tidak tersedia, bagian baterai akan dilewati.
- Untuk hasil paling akurat, jalankan di Termux (bukan proot) agar akses ke info sistem sesuai.
