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
| unbound | `/etc/unbound/unbound.conf.d/zz-keep-probing.conf`(追加ファイル。2027-01-01 に追加)で `infra-keep-probing: yes`。既存の設定ファイルは変更していない | 転送先4つを「停止中」と記憶したあと、問い合わせを外へ送らずに失敗を返し続けた(2027-01-01。04_monitoring.md の 7.2)。既定の no では再確認が最長 900 秒行われないため、1件ずつの確認を続けさせる |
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
- Pi-hole 本体の更新は、定期パッケージ更新(apt)に含まれないため、Rundeck のジョブで行う(8章)

## 7. Zabbix での監視(2026-12-19 に追加。生成AIの設計)

- 独自テンプレート Role-Cache の対象に pihole-FTL.service を加えた(cache001b だけにリンクしているテンプレート)
- pihole-FTL.service が active 以外になると「Service pihole-FTL.service is not active」(軽度の障害)が Global view の「現在の障害」に出て、メールが送られる。active に戻ると解決する
- 定期再起動の時間帯(メンテナンス期間 reboot-sun-1st-0257)は、ほかのサービスと同じく画面に出ない
- Global view の「主要サーバーのプロセス」の表に、列 pihole-FTL を unbound の右隣に加えた(2026-12-19。利用者の指摘)。cache001b の行だけ、動作中は緑、停止は赤。表の位置と大きさは変えていない

## 8. 更新(2026-12-19 に追加。生成AIの設計)

| 対象 | 方法 | 時期 |
|---|---|---|
| Pi-hole 本体(Core・Web・FTL) | Rundeck のジョブ `pihole-update-1st-0305`(グループ pihole)が cache001b で `sudo /usr/local/bin/pihole -up > /dev/null` を実行する | 毎月1日 3:05 |
| ブロックの一覧 | Pi-hole が導入時に登録した定期処理(`/etc/cron.d/pihole` の `pihole updateGravity`) | 毎週日曜(時刻は導入時に 3:01〜4:58 の中から決まる) |

- 時刻の理由: 本体の更新があると pihole-FTL が再起動し、その間は名前解決が止まる。毎月1日は cache001b を 2:59 に再起動するので、その起動後で、メンテナンス期間 reboot-sun-1st-0257(2:57 から 20分。cache001b・dns001b・dns002b が対象)の中にした。同じ日の cache001b のバックアップ(`backup-1st-0400`)は更新のあとになる
- 更新が無い月は、何も変更せずに終わる(pihole-FTL は再起動しない)
- ジョブの結果: `pihole -up` は、更新に失敗しても終了コード 0 で終わる(Pi-hole Core v6.6 の `pihole` の `updatePiholeFunc` が最後に `exit 0` を実行する)。そのため Rundeck では、cache001b に接続できなかった場合を除いて成功と表示される。`/opt/pihole/update.sh` を直接呼ぶ形は、Core・FTL を更新した場合に成功しても終了コード 1 になる(同 v6.6 の `update.sh`)ため使わない
- 更新のあと pihole-FTL が起動しなかった場合は、7章の監視で障害になる(メンテナンス期間が終わる 3:17 以降に「現在の障害」に出て、メールが送られる)
- 更新のあとに 2章の設定を確かめる・直す場合は `pihole.yml` を実行する(値が違う項目だけ直される)
- 手動で更新する場合: cache001b で `sudo pihole -up`(表示で結果が分かる)。版の表示は `pihole -v`
- 初回の更新(2027-01-01 3:05): Core v6.6 → v6.7、Web v6.6.1 → v6.6.2、FTL v6.9 → v6.9.1(3つとも Latest と同じ)。pihole-FTL は 3:05:11 に停止し、3:05:14 に起動した。その間に dns001b で query failed が 8行(3:05:14。メンテナンス期間の中)。FTL.log の 3:00 台にエラーが2行(no such table: main.gravity、domain_in_list("api.github.com") … SQL logic error)出て、以後は出ていない。ジョブは成功
