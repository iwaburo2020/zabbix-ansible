# 07. Pi-hole(広告ドメインのブロック)

設計・設定値は生成AIの設計で、利用者が承認した事項ではない。作業は利用者が実施し、結果の照合は生成AIが行った。

## 1. 構成(2026-12-19 に導入)

- 導入先: cache001b(192.168.200.16、192.168.100.16)。Pi-hole Core v6.6、Web v6.6.1、FTL v6.9
- 名前解決の流れ: 端末 → dns001b・dns002b(named。転送先は 192.168.100.16 のまま) → cache001b の Pi-hole(53番) → 同じ cache001b の unbound(5335番) → 外部の DNS
- 端末、DHCP、dns001b・dns002b の設定は変更していない
- 管理画面: http://192.168.200.16/admin(パスワードは利用者が `sudo pihole setpassword` で設定。リポジトリには書かない)。問い合わせ元は dns001b・dns002b の2台として表示され、端末ごとの集計は出ない
- ブロックの一覧: 導入時の既定(StevenBlack の hosts。91,975 ドメイン)。ブロックしたドメインには 0.0.0.0 を返す

## 2. 設定(既定値から変えたもの)

| 対象 | 設定 | 理由 |
|---|---|---|
| unbound | `/etc/unbound/unbound.conf.d/zz-pihole-port.conf`(追加ファイル)で `port: 5335`。既存の設定ファイルは変更していない。待ち受けアドレスは 0.0.0.0 のまま | 53番を Pi-hole に空けるため |
| Pi-hole | `dns.port = 53`、`dns.upstreams = ["127.0.0.1#5335"]` | unbound に転送するため |
| Pi-hole | `dns.rateLimit.count = 0`、`dns.rateLimit.interval = 0`(問い合わせ数の制限を無効) | 既定は問い合わせ元1台につき 60秒に 1,000件までで、超えると拒否する。問い合わせ元が dns001b・dns002b の2台に集まるため(数秒で 780〜2,165 件の集中が過去にある。04_monitoring.md の 7章) |
| Pi-hole | `ntp.ipv4.active`、`ntp.ipv6.active`、`ntp.sync.active` を false | 既定では NTP サーバーと時刻合わせが有効。OS の時刻合わせ(systemd-timesyncd)と重ねないため |

- 上の設定は `pihole.yml` で保つ(値が違う項目だけ直し、変更したときだけ unbound・pihole-FTL を再起動する)
- Pi-hole の設定ファイルは `/etc/pihole/pihole.toml`(入れ替え前のコピーは `pihole.toml.bk20261219`)

## 3. 導入の手順(手作業。cache001b にユーザー pi でログインして実行)

名前解決を止めないため、仮のポート(5300番)で導入して動作を確かめてから入れ替えた。

1. `sudo install -d -m 755 /etc/pihole` のあと、`/etc/pihole/pihole.toml` に `dns.upstreams = ["127.0.0.1#53"]`、`dns.port = 5300`、ntp の3項目の false を書く
2. `curl -sSL https://install.pi-hole.net | sudo bash /dev/stdin --unattended`(設定ファイルを先に置くと、質問なしで導入される)
3. `sudo pihole setpassword`
4. unbound の追加ファイル(2章)を作り、`sudo unbound-checkconf -o port` が 5335 になることを確かめる
5. `sudo pihole-FTL --config` で `dns.rateLimit.count`・`dns.rateLimit.interval` を 0、`dns.upstreams` を `["127.0.0.1#5335"]` にする
6. `sudo systemctl restart unbound && sudo pihole-FTL --config dns.port 53 && sudo systemctl restart pihole-FTL`(名前解決が止まるのはこの間だけ)

## 4. 戻し方

`sudo systemctl stop pihole-FTL; sudo rm -v /etc/unbound/unbound.conf.d/zz-pihole-port.conf; sudo systemctl restart unbound`(unbound が 53番に戻る。`pihole-FTL` の自動起動を止める場合は `sudo systemctl disable pihole-FTL`)

## 5. 確認した結果(2026-12-19 21:50 ごろ)

- 待ち受け: pihole-FTL が 53番(DNS)と 80・443番(管理画面)、unbound が 5335番
- `dig @192.168.100.18 www.yahoo.co.jp` はアドレスが返り、`dig @192.168.100.18 doubleclick.net` は 0.0.0.0(dns001b 経由でブロックが働いている)

## 6. 未対応・未確認

- cache001b の定期再起動(次は 2026-12-27 2:59)のあとに pihole-FTL が起動しなかった場合は、7章の監視で障害になる(起動時の自動起動は、導入時に有効になっている)
- Pi-hole の更新(`pihole -up`)は定期パッケージ更新(apt)に含まれない

## 7. Zabbix での監視(2026-12-19 に追加。生成AIの設計)

- 独自テンプレート Role-Cache の対象に pihole-FTL.service を加えた(cache001b だけにリンクしているテンプレート)
- pihole-FTL.service が active 以外になると「Service pihole-FTL.service is not active」(軽度の障害)が Global view の「現在の障害」に出て、メールが送られる。active に戻ると解決する
- 定期再起動の時間帯(メンテナンス期間 reboot-sun-1st-0257)は、ほかのサービスと同じく画面に出ない
- Global view の「主要サーバーのプロセス」の表には列を加えていない
