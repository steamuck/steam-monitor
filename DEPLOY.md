# steam-monitor — Ubuntu kurulum ve güncelleme

Repo: https://github.com/steamuck/steam-monitor

Steam'in stable ve beta win64 istemcisini 15 dakikada bir kontrol eder. Yeni derlemede `pattern/` ve `ipc/` TOML dosyalarını üretip bu repoya push eder. Steamuck istemcisi şu adresten okur:

`https://raw.githubusercontent.com/steamuck/steam-monitor/main/{channel}/{component}/{sha256}.toml`

`{channel}` `pattern` veya `ipc`, `{component}` `steamclient` veya `steamui`.

İzleyici [huanyuejue/steam-monitor](https://github.com/huanyuejue/steam-monitor) hattıdır (kaynak: [hazre/steam-monitor](https://github.com/hazre/steam-monitor)). Dosya şeması [OpenSteam001/steam-monitor](https://github.com/OpenSteam001/steam-monitor) ile aynıdır. OpenSteam001'in herkese açık deposu yalnızca üretilmiş protobuf / pattern / ipc dallarını içerir; çalışan zamanlayıcı bu repodadır.

## Tek komut kurulum

Ubuntu sunucuda:

```bash
curl -fsSL https://raw.githubusercontent.com/steamuck/steam-monitor/main/scripts/bootstrap.sh \
  | sudo -E bash
```

Sorular düzgün görünsün diye:

```bash
curl -fsSL https://raw.githubusercontent.com/steamuck/steam-monitor/main/scripts/bootstrap.sh \
  -o /tmp/steam-monitor-bootstrap.sh
sudo -E bash /tmp/steam-monitor-bootstrap.sh
```

Token'ı soruyu atlayarak vermek için (repo yazma yetkisi):

```bash
export GITHUB_TOKEN=ghp_xxxxxxxx
sudo -E bash /tmp/steam-monitor-bootstrap.sh
```

Kurulum sorar:

- GitHub token. `/opt/steamuck/.github_token` varsa onu önerebilir. Token'ın `steamuck/steam-monitor` reposuna push yetkisi olmalı.
- Kontrol aralığı (varsayılan `15min`)
- İlk taramayı hemen başlatma

Yazılanlar:

- Kod: `/opt/steam-monitor`
- Token: `/opt/steam-monitor/.github_token` (600, güncellemede silinmez)
- İndirilen Steam DLL'leri: `/opt/steam-monitor/bins/` (commit edilmez)
- `steam-monitor.timer` — pipeline
- `steam-monitor-self-update.timer` — saatte bir `git pull` ve unit yenileme
- Komut: `steam-monitor-update`

## Tek komut güncelleme

```bash
sudo steam-monitor-update
```

`git fetch` + fast-forward `origin/main`, systemd unit'lerini yeniler. Token, `bins/` ve `.install.env` durur.

Kod zaten saatte bir kendiliğinden güncellenir. Steam imzaları timer aralığında kendiliğinden yayınlanır.

## Günlük

```bash
systemctl status steam-monitor.timer
journalctl -u steam-monitor -n 100 --no-pager
sudo systemctl start steam-monitor.service
```

Çözüm başarısız olursa hiçbir TOML push edilmez. Repoda `Pattern resolve blocked` başlıklı bir issue açılır.
