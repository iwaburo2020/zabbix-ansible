# 06. Rundeck(ジョブ管理ツール)

## 1. 導入の判断

- 判断日:2026-11-03
- 結果:導入する

## 2. 公式資料で確認した内容(2026-11-03)

| 項目 | 内容 |
|---|---|
| 版 | 6.3.0(Debian/Ubuntu 用は `rundeck_6.3.0-20261022-1_all.deb`。CPU に依存しない Java アプリ) |
| Java | 17 以上 25 まで。Ubuntu 26.04 amd64 には openjdk-21-jre-headless がある |
| 公式の最小構成 | 2 CPU、メモリ 8GB(Java に 4GB)。専用サーバーを前提とした構成で、どの候補ホストも満たさない |
| Java ヒープの初期設定 | 最大 1024MB・初期 256MB(インストーラーの初期設定) |
| DB | H2(組み込み DB)はテスト用。本番は PostgreSQL などを使う |
| 接続方式 | Rundeck サーバーから各ホストへ SSH で接続してコマンドを実行する。管理されるホストには何もインストールしない |
| スケジュール | Quartz 形式の cron 式。第2土曜は `7#2`、第4土曜は `7#4`、月末日は `L` で書ける。「第2・第4土曜の翌日(日曜)」は cron 式1つでは書けない |

## 3. 候補ホストのメモリ(2026-11-03 実測、free -m)

| ホスト | total | available |
|---|---|---|
| raspberrypi-zabbix | 7818MB | 7220MB |
| raspberrypi-desktop | 7116MB | 6312MB(/ の空き 44G) |
| humidai002 | 8058MB | 7586MB |

## 4. 決定事項(2026-11-03)

| 項目 | 内容 |
|---|---|
| Rundeck を動かすホスト | raspberrypi-desktop。Java のヒープは初期設定(最大 1024MB)で開始し、導入後のメモリの状態は Zabbix(Linux by Zabbix agent)で確認する |
| DB | raspberrypi-desktop の既存の PostgreSQL 18 に、Zabbix とは別のデータベース `rundeck` を作る |
| SSH 接続 | Rundeck 用の SSH 鍵を新しく作る。公開鍵は Ansible の inventory と同じユーザー・ポートで、各ホストへ Ansible で配る |
| ジョブにする処理(初回) | パッケージ更新、OS 再起動、再起動に必要なフラグ作成(`make_flagfile.sh`)、月次バックアップ(backup001 が NFS ブートのホストのバックアップを取る処理を含む) |
| ジョブにしない処理(初回) | `lan.sh` などのその他の定期実行、OS 標準・パッケージ由来の定義、端末機2台(humidai001b、humidai002)。crontab のまま運用する |
| 移行の方針 | 稼働後、ジョブに移行できる処理は段階的にジョブへ移行する(すべては移行しない) |
| raspberrypi-zabbix | ジョブにする(元の設計どおり) |
| raspberrypi-desktop | cron のまま運用する。Rundeck 本体と DB が動くため、ジョブで再起動すると実行中に Rundeck が止まり、結果を記録できない |
| crontab の変更時期 | Rundeck の導入作業の中で、ジョブへの切り替えと同じタイミングで行う |

## 5. 定期処理の変更(ジョブへの切り替えと同じタイミングで反映)

### 5.1 raspberrypi-desktop(cron のまま、月末日だけ実行する)

| 処理 | 実施日 | 時刻 |
|---|---|---|
| パッケージ更新(`package_fullupdate.sh`) | 月末日 | 20:00 |
| フラグ作成(`make_flagfile.sh`) | 月末日 | 21:58 |
| 再起動(`stop.sh reboot`) | 月末日 | 21:59 |
| バックアップ(`backup_file.sh`) | 月末日 | 23:00 |

- 決定の経緯:2026-11-03 に生成AIの推奨案で「第3土曜とその翌日」と記録していたが、利用者の希望は「月1回、月末」だった。2026-11-15 に、月末日だけの実行にする上の内容で実施した(`rundeck_desktop_cron_monthly.yml`)。日時などの設定値は生成AIの設計で、利用者が承認した事項ではない
- 日曜と毎月1日に再起動しなくなったため、同じ時刻の Rundeck のジョブ(1:57 起動のフラグ作成・再起動、毎月1日 2:00 の ntp001 のバックアップ)と重ならない
- 月末日の 20:00〜22:00 に起動する Rundeck のジョブは無い(パッケージ更新は 12:00〜18:00 に起動する)
- バックアップは、利用者の指示で再起動の後にした(今までと同じく再起動の61分後)
- パッケージ更新は、月3回(第2土曜・第4土曜・月末日)から月1回になった
- `/etc/crontab`:今までの8行は行頭 `#` でコメントにし、月末日の3行を追加した。月末日の判定は `test $( date -d '+1 day' +\%d ) -eq 1`。変更前のコピーは `/etc/crontab.bk20261115`
- root の crontab:`00 3 1 * *` の `backup_file.sh` の行を `00 23 28-31 * * test $( date -d '+1 day' +\%d ) -eq 1 && /usr/local/script/backup_file.sh >> /var/log/backup_file.log` に置き換えた

### 5.2 backup001 の web001b・web002b の毎月15日のバックアップ

- 廃止する(2026-11-03 決定)。毎月15日のジョブは作らない
- backup001 の root の crontab にある毎月15日の2行(web001 5:00、web002 5:30)は、ジョブへの切り替えと同じタイミングで削除する
- 毎月1日のバックアップ(ntp002 3:30、ntp003 4:00、web001 5:00、web002 5:30)は、月次バックアップとしてジョブにする

## 6. 未決定事項

- ジョブの詳細設計(対象ホスト、ジョブの分け方、スケジュールの書き方、再起動ジョブの扱いなど)

## 7. 導入と移行の結果(2026-11-10〜2026-12-01)

### 7.1 Rundeck 本体

| 項目 | 内容 |
|---|---|
| ホスト | raspberrypi-desktop(`http://192.168.200.4:4440`) |
| 版 | Rundeck 6.3.0(apt のパッケージ `rundeck`。hold で固定)、Java は openjdk 17 |
| DB | raspberrypi-desktop の PostgreSQL 18 のデータベース `rundeck`(接続ユーザー `rundeck`) |
| 自動起動 | `rundeckd`。raspberrypi-desktop の再起動後に自動で起動することを確認(2026-11-15) |
| API トークン | humidai002 の `~/.rundeck_api_token`(権限 600)。リポジトリには含めない |
| プロジェクト | `infra`。ノードは inventory のグループ `rundeck_nodes` から作る |
| SSH | Rundeck 用の鍵 `/var/lib/rundeck/.ssh/id_rsa`。公開鍵は各ノードの接続ユーザーの `authorized_keys` に追加 |

### 7.2 playbook(実行順)

| playbook | 内容 |
|---|---|
| `rundeck_db.yml` | データベースと接続ユーザーの作成 |
| `rundeck_server.yml` | Java と Rundeck 本体の導入 |
| `rundeck_admin.yml` | admin のパスワード変更 |
| `rundeck_ssh.yml` | SSH 鍵の作成と、`rundeck_nodes` への公開鍵の配布 |
| `rundeck_api_token.yml` | API トークンの設定 |
| `rundeck_project.yml` | プロジェクトの作成とノードの登録(ノードを増やしたときは再実行する) |
| `rundeck_node_check.yml` | Rundeck から全ノードへコマンドを実行できるかの確認 |
| `rundeck_jobs.yml` | ジョブの登録・更新(定義は `vars/rundeck_jobs.yml`) |
| `rundeck_jobs_next.yml` | 各ジョブの次回実行と直近の実行結果の表示 |
| `rundeck_cron_package_off.yml` | `/etc/crontab` のパッケージ更新の行をコメントにする |
| `rundeck_cron_reboot_off.yml` | `/etc/crontab` のフラグ作成・再起動の行をコメントにする |
| `rundeck_cron_backup_off.yml` | backup001 の root の crontab のバックアップの行を止める |
| `rundeck_cron_backup_self_off.yml` | 指定したホストの root の crontab で、自分自身のバックアップ(毎月1日の `backup_file.sh`)の行をコメントにする |
| `rundeck_desktop_cron_monthly.yml` | raspberrypi-desktop の定期処理を月末日だけの実行に変更する(5.1) |
| `rundeck_nas_cron_reboot_time.yml` | nas001b のフラグ作成・再起動を 0:28・0:29 に変更する(9章) |
| `rundeck_proxy_cron_nfs_time.yml` | proxy001b の `chk_umnt.sh`・`chk_mnt.sh` を 0:20・0:40 に変更する(9章) |
| `rundeck_zabbix_sender.yml` | raspberrypi-desktop に `zabbix-sender` を導入する(11章) |
| `rundeck_zabbix_notify_plugin.yml` | 通知プラグイン `ZabbixSenderNotification` を配置して Rundeck を再起動する(11章) |
| `rundeck_zabbix_notify_test.yml` | 通知プラグインの動作試験(試験用のジョブを登録・実行して削除する。11章) |
| `rundeck_cron_misc_off.yml` | root の crontab の `roothints.sh`(dns001b、dns002b)、`system_restart.sh`(gps001b)、`chk_umnt.sh`・`chk_mnt.sh`(proxy001b)、`chronyc makestep`(logbackup001)の行をコメントにする |

### 7.3 ノード(17台)

| 追加日 | ノード |
|---|---|
| 2026-11-10〜2026-11-15 | ntp001、ntp002、ntp003、ntp004、web001b、web002b、backup001(backup001 の接続先は 192.168.200.22 のポート 2222) |
| 2026-11-18 | gps001b、dns001b、dns002b、cache001b、raspberrypi-zabbix |
| 2026-11-20 | dhcp001b、wap001b、logbackup001(接続ユーザーは almalinux)、nas001b、proxy001b |

- 接続ユーザーとポートは inventory と同じ。17台とも Rundeck 用の鍵で接続し、パスワードなしの sudo が使えることを確認済み

### 7.4 ジョブ(61個、すべてスケジュール有効)

時刻・対象・コマンドは、移行前の cron と同じ。同じ時刻のノードは1つのジョブにまとめ、同時実行数を台数にしている。

| 処理 | ジョブ名 | 起動 | 対象ノード |
|---|---|---|---|
| パッケージ更新(第2土曜・第4土曜は `package_update.sh`、月末日は `package_fullupdate.sh`) | `update-2sat-1200`、`update-4sat-1200`、`fullupdate-eom-1200` | 第2土曜・第4土曜・月末日 12:00 | gps001b、wap001b、backup001 |
| 〃 | `update-2sat-1300`、`update-4sat-1300`、`fullupdate-eom-1300` | 同じ3つの日の 13:00 | dns001b、dns002b |
| 〃 | `update-2sat-1400`、`update-4sat-1400`、`fullupdate-eom-1400` | 同じ3つの日の 14:00 | raspberrypi-zabbix、cache001b |
| 〃 | `update-2sat-1500`、`update-4sat-1500`、`fullupdate-eom-1500` | 同じ3つの日の 15:00 | ntp001、ntp002、ntp003、dhcp001b |
| 〃 | `update-2sat-1600`、`update-4sat-1600`、`fullupdate-eom-1600` | 同じ3つの日の 16:00 | ntp004、web001b、web002b |
| 〃 | `update-2sat-1700`、`update-4sat-1700`、`fullupdate-eom-1700` | 同じ3つの日の 17:00 | nas001b |
| 〃 | `update-2sat-1800`、`update-4sat-1800`、`fullupdate-eom-1800` | 同じ3つの日の 18:00 | proxy001b |
| 翌日の再起動(日曜:9〜15日は x:58 に `make_flagfile.sh`、9〜15日・23〜29日は x:59 に `stop.sh reboot`) | `flag-reboot-sun-0028` | 日曜 0:27 | nas001b(x:58 は 0:28、x:59 は 0:29) |
| 〃 | `flag-reboot-sun-0058` | 日曜 0:57 | ntp001、dns001b |
| 〃 | `flag-reboot-sun-0158` | 日曜 1:57 | ntp002、raspberrypi-zabbix、dns002b |
| 〃 | `flag-reboot-sun-0258` | 日曜 2:57 | ntp003、cache001b |
| 〃 | `flag-reboot-sun-0358` | 日曜 3:57 | ntp004、web001b、web002b、dhcp001b |
| 〃(proxy001b は 23〜29日にも `make_flagfile.sh` を実行) | `flag-reboot-sun-0558` | 日曜 5:57 | proxy001b |
| 翌日の再起動(毎月1日:x:58 に `make_flagfile.sh`、x:59 に `stop.sh reboot`) | `flag-reboot-1st-0028`、`0058`、`0158`、`0258`、`0358`、`0558` | 毎月1日 0:27・0:57・1:57・2:57・3:57・5:57 | 日曜のジョブと同じ |
| 当日の再起動(第2土曜・月末日:フラグ作成のあと再起動。第4土曜:再起動のみ) | `flag-reboot-2sat-2315`、`reboot-4sat-2320`、`flag-reboot-eom-2315` | 23:14 起動(第4土曜は 23:19)。23:15 フラグ作成、23:20 再起動 | gps001b |
| 〃 | `flag-reboot-2sat-2328`、`reboot-4sat-2329`、`flag-reboot-eom-2328` | 23:27 起動(第4土曜は 23:28)。23:28 フラグ作成、23:29 再起動 | backup001 |
| 〃 | `flag-reboot-2sat-2358`、`reboot-4sat-2359` | 23:57 起動(第4土曜は 23:58)。23:58 フラグ作成、23:59 再起動 | wap001b |
| 〃 | `flag-reboot-eom-2358` | 月末日 23:57 起動。23:58 フラグ作成、23:59 再起動 | wap001b |
| 〃(`stop.sh` を `setsid -f` で起動する。7.5) | `flag-reboot-eom-2358-logbackup001` | 月末日 23:57 起動。23:58 フラグ作成、23:59 再起動 | logbackup001 |
| バックアップ(`backup_file.sh`) | `backup-1st-0100` | 毎月1日 1:00 | gps001b、wap001b |
| 〃 | `backup-1st-0150` | 毎月1日 1:50 | backup001 |
| 〃 | `backup-1st-0200` | 毎月1日 2:00 | ntp001、dns001b |
| 〃 | `backup-1st-0300` | 毎月1日 3:00 | raspberrypi-zabbix、dns002b |
| 〃 | `backup-1st-0400` | 毎月1日 4:00 | cache001b |
| 〃 | `backup-1st-0500` | 毎月1日 5:00 | dhcp001b |
| 〃 | `backup-1st-0600` | 毎月1日 6:00 | nas001b |
| 〃 | `backup-1st-0700` | 毎月1日 7:00 | proxy001b |
| NFS ブートのホストのバックアップ(backup001 上で `backup_file_nfs.sh <ホスト>`) | `backup-nfs-ntp002-1st-0330`、`backup-nfs-ntp003-1st-0400`、`backup-nfs-ntp004-1st-0430`、`backup-nfs-web001-1st-0500`、`backup-nfs-web002-1st-0530` | 毎月1日 3:30・4:00・4:30・5:00・5:30 | backup001 |
| logbackup001 に収集したログの保管(`log_archive.sh`) | `log-archive-1st-0800` | 毎月1日 8:00 | logbackup001 |
| ルートヒントの更新(`roothints.sh`) | `roothints-sat-2359` | 毎週土曜 23:59 | dns001b |
| 〃 | `roothints-sun-2359` | 毎週日曜 23:59 | dns002b |
| GPS 用の再起動・設定の切り替え(`system_restart.sh`) | `system-restart-hourly-59` | 毎時59分 | gps001b |
| Pi-hole 本体の更新(`pihole -up`) | `pihole-update-1st-0305` | 毎月1日 3:05 | cache001b |

- `backup-nfs-ntp004-1st-0430` は cron に定義が無かった。時刻はスケジュール表の 4:30
- `backup-1st-0200` は、2026-11-15 に `backup-ntp001-1st-0200` として登録し、2026-11-20 に dns001b を加えて名前を変えた(uuid は同じ)
- gps001b の 23:20 の再起動は、23:59 の `system_restart.sh`(2026-11-21 から Rundeck の `system-restart-hourly-59`)による2回目の再起動の前提になるため、時刻を変えていない
- `roothints-sat-2359`、`roothints-sun-2359`、`system-restart-hourly-59` は 2026-11-21 に追加した。cache001b の `roothints.sh`(systemd から起動)はジョブにしない(8章)
- `system-restart-hourly-59` が月末日の 21:59(raspberrypi-desktop の再起動の時刻)に実行されなくても、1回分を飛ばすだけで影響はない(gps001b の流れは 23:20 の再起動が起点)
- logbackup001 は、移行前の cron と同じく月末日の再起動だけ(パッケージ更新とバックアップの行は cron に無かった)
- `log-archive-1st-0800` は cron からの移行ではなく、2026-11-23 に新しく追加した(10章)
- `pihole-update-1st-0305` は cron からの移行ではなく、2026-12-19 に新しく追加した(時刻の理由とコマンドの終了コードは 07_pihole.md の8章)
- `flag-reboot-eom-2358-logbackup001` は、2026-12-01 に `flag-reboot-eom-2358`(wap001b、logbackup001)から logbackup001 を分けて追加した(時刻は同じ。経緯は 7.7)
- フラグ作成・再起動のジョブは、予定の時刻より前に起動し、対象ノードの時計で予定の時刻まで待ってから実行する。予定の時刻を過ぎていても実行する。フラグ作成が失敗しても再起動は実行する(cron と同じ動き)
- 日曜のジョブは毎週起動し、日付が条件に合わない日は `skip: day <日>` と表示して終わる

### 7.5 ジョブのコマンドの書き方(実機で確認)

- Rundeck のコマンドのステップは、引用符を外して実行する。引用符が必要なコマンド(`sudo /bin/sh -c '…'` など)は使えない
- `>`、`;`、`|`、`$( )`、`$(( ))`、`case`、`set -o pipefail` は使える
- パッケージ更新:`sudo /bin/sh -c /usr/local/script/package_update.sh > /dev/null`
- バックアップ:`set -o pipefail; sudo /usr/local/script/backup_file_nfs.sh <ホスト> | sudo tee -a /var/log/backup_file_<ホスト>.log > /dev/null`(cron の `>>` と同じログファイルに追記する。スクリプトのエラー出力は Rundeck の実行ログに残る)
- 自分自身のバックアップ:`set -o pipefail; sudo /usr/local/script/backup_file.sh | sudo tee -a /var/log/backup_file.log > /dev/null`
- `roothints.sh`:`sudo /usr/local/script/roothints.sh > /dev/null`
- `system_restart.sh`:`set -o pipefail; sudo /usr/local/script/system_restart.sh | sudo tee /var/log/system_restart2.log > /dev/null`(cron の `>` と同じく、ログファイルを毎回上書きする)
- Pi-hole 本体の更新:`sudo /usr/local/bin/pihole -up > /dev/null`
- `log_archive.sh`:`set -o pipefail; sudo /usr/local/script/log_archive.sh | sudo tee -a /var/log/log_archive.log > /dev/null`(手動実行のときと同じログファイルに追記する)
- logbackup001 の再起動:`sudo setsid -f /usr/local/script/stop.sh reboot > /dev/null 2>&1 < /dev/null`(`stop.sh` を SSH の接続から切り離して起動し、コマンドはすぐに終了する。再起動は約10秒後に始まる。`2>&1` と `<` が使えることも 2026-12-01 に確認した)。ジョブの「成功」は `stop.sh` を起動できたという意味で、`stop.sh` の表示は Rundeck に出ない。logbackup001 以外の再起動は `sudo /usr/local/script/stop.sh reboot > /dev/null` のまま
- NFS ブートのホストのバックアップ(2027-01-01 から):コマンドを2つ並べ、`if [ ${node.name} = backup001 ]; then …; fi` で実行先を分ける(08_nfs_boot.md の 9章)。`${node.name}`、`if [ … = … ]`、`test` が使えることを 2027-01-01 に確認した

### 7.6 cron の変更

| ホスト | ファイル | 変更 | 変更前のコピー |
|---|---|---|---|
| ntp004 | `/etc/crontab` | パッケージ更新3行、フラグ作成・再起動5行をコメントにした | `/etc/crontab.bk20261113`、`/etc/crontab.bk20261114` |
| ntp001、ntp002、ntp003、web001b、web002b | `/etc/crontab` | パッケージ更新3行、フラグ作成・再起動5行をコメントにした | `/etc/crontab.bk20261114` |
| backup001 | root の crontab | 毎月1日の `backup_file_nfs.sh` 4行(ntp002・ntp003・web001・web002)をコメントにし、毎月15日の2行(web001・web002)を削除した(2026-11-15) | なし(crontab コマンドで変更) |
| ntp001 | root の crontab | 毎月1日 2:00 の `backup_file.sh` の行をコメントにした(2026-11-15) | なし(crontab コマンドで変更) |
| raspberrypi-desktop | `/etc/crontab`、root の crontab | 月末日だけの実行に変更した(2026-11-15。内容は 5.1) | `/etc/crontab.bk20261115` |
| nas001b | `/etc/crontab` | フラグ作成2行を 4:58 から 0:28 に、再起動3行を 4:59 から 0:29 に変更した(2026-11-15) | `/etc/crontab.bk20261115` |
| proxy001b | root の crontab | `chk_umnt.sh` を毎週日曜 4:50 から 0:20 に、`chk_mnt.sh` を毎週日曜 5:10 から 0:40 に変更した(2026-11-15) | なし(crontab コマンドで変更) |
| gps001b、dns001b、dns002b、cache001b、raspberrypi-zabbix | `/etc/crontab`、root の crontab | パッケージ更新3行、フラグ作成・再起動5行、毎月1日の `backup_file.sh` の行をコメントにした(2026-11-20) | `/etc/crontab.bk20261120` |
| dhcp001b、wap001b、backup001 | `/etc/crontab`、root の crontab | パッケージ更新3行、フラグ作成・再起動5行、毎月1日の `backup_file.sh` の行をコメントにした(2026-11-20) | `/etc/crontab.bk20261120` |
| logbackup001 | `/etc/crontab` | 月末日のフラグ作成・再起動2行をコメントにした(2026-11-20) | `/etc/crontab.bk20261120` |
| nas001b | `/etc/crontab`、root の crontab | パッケージ更新3行、フラグ作成・再起動5行、毎月1日の `backup_file.sh` の行をコメントにした(2026-11-20) | `/etc/crontab.bk20261120` |
| proxy001b | `/etc/crontab`、root の crontab | パッケージ更新3行、フラグ作成・再起動6行、毎月1日の `backup_file.sh` の行をコメントにした(2026-11-20) | `/etc/crontab.bk20261120` |
| dns001b、dns002b | root の crontab | `roothints.sh` の行(dns001b は毎週土曜 23:59、dns002b は毎週日曜 23:59)をコメントにした(2026-11-21。Rundeck のジョブへ移行) | なし(crontab コマンドで変更) |
| gps001b | root の crontab | `system_restart.sh` の行(毎時59分)をコメントにした(2026-11-21。Rundeck のジョブへ移行) | なし(crontab コマンドで変更) |
| proxy001b | root の crontab | `chk_umnt.sh`(毎週日曜 0:20)と `chk_mnt.sh`(毎週日曜 0:40)の行をコメントにした(2026-11-21。廃止) | なし(crontab コマンドで変更) |
| logbackup001 | root の crontab | `chronyc makestep`(30分ごと)の行をコメントにした(2026-11-21。廃止。chronyd が定期的に時刻同期していることを確認:`chronyc sources` の同期先 `^*` の Reach が 377、`Leap status` が Normal) | なし(crontab コマンドで変更) |

- root の crontab は crontab コマンドで変更したため、変更前のコピーは無い
- `/etc/crontab` と root の crontab の変更は、`rundeck_cron_package_off.yml`、`rundeck_cron_reboot_off.yml`、`rundeck_cron_backup_self_off.yml` で行った(proxy001b は `-e cron_expected_lines=6`、logbackup001 は `-e cron_expected_lines=2` で `rundeck_cron_reboot_off.yml` だけを実行)。2026-11-21 の変更は `rundeck_cron_misc_off.yml` で行った

### 7.7 実行結果

| 日付 | 内容 | 結果 |
|---|---|---|
| 2026-11-14 | パッケージ更新(第2土曜、15:00 と 16:00) | 6台とも成功 |
| 2026-11-15 | フラグ作成・再起動(日曜) | 4つのジョブとも成功。Zabbix の「has been restarted」の検知時刻は、cron で実行した 2026-11-01 とほぼ同じ(差は最大10秒) |

| 2026-11-21〜2026-11-22 | `roothints-sat-2359`(dns001b)、`roothints-sun-2359`(dns002b)の初回 | 成功 |
| 2026-11-21〜2026-12-01 | `system-restart-hourly-59`(gps001b、毎時59分) | 2026-11-29 14時の時点で196回、成功率 100%。11/28・11/30 とも、23:20 の再起動のあと 23:59 に2回目の再起動(起動 23:59:19)、翌日 0:59 の回で GPS 用の設定に切り替え(gpsd は 1:02 に復帰)。再起動した回もジョブの結果は成功と表示される |
| 2026-11-28(第4土曜) | パッケージ更新(12:00〜18:00、7つのジョブ、16台) | 全台成功 |
| 2026-11-28(第4土曜) | 当日の再起動(gps001b 23:20、backup001 23:29、wap001b 23:59) | 3つのジョブとも成功。gps001b と wap001b は予定どおり再起動。backup001 は再起動していない(下の注) |
| 2026-11-29(日) | フラグ作成・再起動(6つのジョブ) | 6つとも成功。nas001b は 0:29 に再起動(起動 0:30:55)、proxy001b は 5:59(起動 6:00:02)。ntp001、dns001b、dns002b、raspberrypi-zabbix、cache001b、ntp004、web001b、web002b、dhcp001b は予定の時刻に再起動。ntp002 と ntp003 は予定の時刻ではなく 0:30〜0:31 に起動(9.5) |
| 2026-11-30(月末日) | パッケージ更新(12:00〜18:00、7つのジョブ、16台) | 全台成功 |
| 2026-11-30(月末日) | 当日の再起動(gps001b 23:20、backup001 23:29、wap001b・logbackup001 23:59) | gps001b、backup001、wap001b は成功。logbackup001 は再起動した(起動 23:59:30)が、ジョブは失敗と表示された(下の注) |
| 2026-11-30(月末日) | raspberrypi-desktop(cron) | 20:00 `package_fullupdate.sh`(20:00:01〜20:00:39、10個を更新)、21:59 再起動(起動 22:00:22)、23:00 バックアップ(`backup end 20261130`) |
| 2026-12-01 | 毎月1日のフラグ作成・再起動(6つのジョブ) | 6つとも成功。13台とも予定の時刻に再起動(ntp002 と ntp004 は 0:32 ごろにも再起動。9.5) |
| 2026-12-01 | バックアップ(`backup-1st-*` 8個、`backup-nfs-*` 5個) | 13個とも成功 |
| 2026-12-01 | `log-archive-1st-0800` の初回 | 成功(8:00:00〜8:12:46。10.4) |

- backup001(2026-11-28):22:00:49 から約9分間 ICMP に応答しなかったため、利用者が 22:10 に手動で再起動した(起動 22:09:06)。12:03 のパッケージ更新(26個)のあとの再起動なので、更新は反映されている。起動時に `/etc/rc.local` が `/var/tmp/reboot` を削除したため、23:29 の `stop.sh reboot`(23:29:01 に実行)は再起動せずに終了した。ジョブの結果は成功
- logbackup001(2026-11-30):`stop.sh reboot` の実行中に再起動で SSH の接続が切れ、Rundeck がコマンドの終了を受け取れなかった(実行番号 2051、`Broken transport; encountered EOF`)。logbackup001(AlmaLinux)だけで起きた。利用者の決定(2026-12-01)で、成功と表示されるようにコマンドを変えた。`stop.sh` を `setsid -f` で起動する形を 2026-12-01 9:07 に Rundeck から試験し(実行番号 2181、成功、起動 9:07:49)、logbackup001 を別のジョブ `flag-reboot-eom-2358-logbackup001` に分けて登録した(コミット ae1649f、ジョブ60個)
- 起動日時は各サーバーの `uptime -s`、再起動の検知は Zabbix の「has been restarted」で確認した
- `ansible.cfg` に `interpreter_python = auto_silent` を追加した(2026-11-28、コミット 75ee615)。Python の自動検出の WARNING を出さないため

## 8. 引き継ぎ課題(2026-12-01 時点)

2026-11-23 時点の課題(2026-11-28・11-29・11-30・12-01 の初回の実行結果の確認、`log-archive-1st-0800` の初回の確認)は、2026-12-01 に完了した(7.7、9.5、10.4)。

| No | 内容 |
|---|---|
| 1 | 完了(2026-12-13 に確認):2026-12-12(第2土曜)に初めて動いた8個(`update-2sat-1200`・`1300`・`1400`・`1700`・`1800`、`flag-reboot-2sat-2315`・`2328`・`2358`)は、すべて succeeded。12/13(日)の `flag-reboot-sun-0028`・`0058`・`0158`・`0258`・`0358`・`0558` も、すべて succeeded。60個のうち succeeded 以外は、11/30 の `flag-reboot-eom-2358`(logbackup001 が失敗。12/1 に対応済み)と、まだ実行されていない `flag-reboot-eom-2358-logbackup001` だけ。Zabbix の「Rundeck job failed」は、試験用の test/notify-test(12/12 19:23:55)だけで、定期ジョブの失敗は無い |
| 2 | 2026-12-31(月末日)の `flag-reboot-eom-2358-logbackup001` の初回の実行結果の確認(ジョブが成功と表示され、logbackup001 が 23:59 に再起動すること) |

- cache001b の `roothints.sh`(cron ではなく systemd から起動)は、ジョブにしない(2026-11-21 利用者が決定)。11/17 の方針では dns001b・dns002b とそろえてジョブにする予定だったが、生成AIが、cache001b の起動方法が他の2台と違うことを問題であるかのように取り上げて対応を混乱させたため、ジョブ化をやめた。cache001b の `roothints.sh` は今の起動方法のまま変更しない

## 9. NFS ブートのサーバーが 5:00 ごろにもう一度再起動していた件(2026-11-15)

### 9.1 事象

NFS ブートのサーバー(ntp002、ntp003、ntp004、web001b、web002b)のうち数台が、予定の再起動のあと 5:00 ごろにもう一度再起動していた。Zabbix の検知は、2026-11-15 が ntp002・ntp003・web001b・web002b(5:02 ごろ)、2026-11-01 が ntp002・ntp004・web001b・web002b(5:02〜5:03 ごろ)、2026-10-25 が ntp002(5:01)。cron で運用していたときからある動きで、Rundeck への移行が原因ではない。

### 9.2 確認した事実

| 項目 | 内容 |
|---|---|
| nas001b の再起動 | 4:59 に定期再起動し、2026-11-15 は 5:01 から起動の記録がある(利用者確認) |
| NFS ブートの4台の起動時刻 | 2026-11-15 の 5:00:36〜5:01:39(`uptime -s`) |
| watchdog の設定 | ntp001〜ntp004、web001b、web002b の6台とも `RuntimeWatchdogUSec=1min`、`RebootWatchdogUSec=2min`。dmesg に `Watchdog running with a hardware timeout of 1min.` |
| 設定の出どころ | `/usr/lib/systemd/system.conf.d/40-rpi-enable-watchdog.conf`(OS 標準のファイル)。`/etc` 側に追加の設定は無い |
| ntp001 | NFS ブートではない(microSD 起動)。watchdog の設定は同じだが、5:00 ごろの再起動は無い |

### 9.3 原因の判断

nas001b が再起動で止まっている約2分の間、`/` を nas001 に置いている NFS ブートのサーバーは `/` を読み書きできない。その間に systemd が1分を超えて止まると、watchdog が強制的に再起動する。時刻・対象・設定が一致するため、原因は nas001b の定期再起動と判断した。

未確認:強制的な再起動だったことを直接示すログ、日によって再起動しない台がある理由。

### 9.4 対応(2026-11-15 に実施。生成AIの設計で、利用者が承認した事項ではない)

| 項目 | 内容 |
|---|---|
| watchdog | 変更しない(OS 標準の設定のまま) |
| nas001b | フラグ作成・再起動を 4:58・4:59 から 0:28・0:29 に変更した。NFS ブートのサーバーの予定の再起動(1:59〜3:59)より前に nas001b を再起動する |
| proxy001b | nas001b の再起動に合わせた `chk_umnt.sh`・`chk_mnt.sh`(毎週日曜)を、4:50・5:10 から 0:20・0:40 に変更した |

- 毎月1日 5:00 のバックアップ(web001、dhcp001b)が、nas001b の再起動(今までは 4:59)の直後に始まる状態も無くなった
- NFS ブートのサーバーが nas001b の再起動時(0:30 ごろ)に再起動すること自体は残る。その後に予定の再起動を行うため、予定の再起動のあとにもう一度再起動することは無くなる
- 23〜29日の日曜は、NFS ブートのサーバーの予定の再起動が行われない場合がある。0:30 ごろに再起動すると起動時に `/etc/rc.local` が `/var/tmp/reboot` を削除し、この日は `make_flagfile.sh` を実行しないため(`stop.sh reboot` は `/var/tmp/reboot` があるときだけ再起動する)。その場合は、0:30 ごろの再起動が更新後の再起動になる

### 9.5 対応後の結果(2026-11-29、2026-12-01)

| 日付 | nas001b | NFS ブートのサーバー |
|---|---|---|
| 2026-11-29(日、23〜29日) | 0:29 に再起動(起動 0:30:55) | ntp002(起動 0:30:49)と ntp003(起動 0:31:01)は 0:30 ごろに再起動し、予定の時刻(1:59、2:59)には再起動していない。ntp004、web001b、web002b は予定の 3:59 に再起動 |
| 2026-12-01(毎月1日) | 0:29 に再起動(起動 0:30:55) | ntp002 と ntp004 は 0:32 ごろと予定の時刻(1:59、3:59)の2回再起動。ntp003、web001b、web002b は予定の時刻の1回だけ |

- 5:00 ごろの再起動は、2日とも無かった
- nas001b の再起動の直後(0:30 ごろ)の再起動は残っており、日によって対象のサーバーが変わる。設定は変更していない

## 10. logbackup001 に収集したログの保管(2026-11-21〜2026-11-23)

### 10.1 利用者の設計

- logbackup001 は、ネットワーク機器を含め Windows を除く全サーバーのログを rsyslog で `/log_backup/<ディレクトリ>/YYYYMMDD_messages.log` に収集している。これをサーバー上に溜めず、月ごとにアーカイブ(tar.gz)して保管先に格納する
- 転送経路は logbackup001 → proxyvm001 → NAS(logbackup001 から NAS へ直接書き込まない)。proxyvm001 にはログを残さない
- 保管先の容量をもとに保管期間を決め、過ぎたファイルは削除する
- logbackup001 の `/log_backup` には、当月を含めて残す。実行は翌月の初旬に前月分を行う
- 自動化したものを Rundeck のジョブで管理する
- 初代のログバックアップサーバー log001 のログを先に処理する

### 10.2 構成

| 項目 | 内容 |
|---|---|
| アーカイブの作成場所 | logbackup001 に接続した外付けHDD(BUFFALO HD-LDS-A、931.5G)。XFS(ラベル `log_archive`)で `/log_archive` にマウント。`/etc/fstab` に `UUID=b9ebb933-3fd0-4fbe-ab59-26383c28b871 /log_archive xfs defaults,nofail 0 0` を追加(変更前のコピーは `/etc/fstab.bk20261122`) |
| 受け取り | proxyvm001(192.168.200.15)の `D:\log_archive`。1ファイルずつ受け取り、NAS で SHA256 の一致を確認したら削除する |
| 保管先 | NAS(アイオーデータ LAN-DISK(HDL-CE))の `\\LANDISK-EF9038\log_backup\RaspberryPi_log\<フォルダ>` |
| 転送 | logbackup001 の root の鍵 `/root/.ssh/id_ed25519_logarchive` で、proxyvm001 のユーザー user に SSH・scp で接続する。公開鍵は proxyvm001 の `C:\ProgramData\ssh\administrators_authorized_keys` に `from="192.168.200.10"` を付けて登録(変更前のコピーは `administrators_authorized_keys.bk20261122`) |
| アーカイブの単位 | `/log_backup` のディレクトリごと・月ごとの tar.gz。名前は `YYYYMM_<ディレクトリ名>.tar.gz`(log001 から作ったものは `YYYYMM_<ディレクトリ名>_log001.tar.gz`) |
| NAS の保管先フォルダ | IPアドレス名のディレクトリは `999_Other`。それ以外はドメイン名(`.raspberrypi.local`、`.racpberrypi.local`)を除き、`nvr`・`swx`・`wlx` で始まるものは `network`、残りは数字の直後の末尾の `b` を除いた名前のフォルダ。無ければ作る |
| NAS の保管期間 | 60か月。名前が `YYYYMM_` で始まる tar.gz のうち、期間を過ぎたものを実行ごとに削除する |

### 10.3 スクリプト

| 項目 | 内容 |
|---|---|
| 場所 | logbackup001 の `/usr/local/script/log_archive.sh`(実体は nas001 の `/nfs/script`)。186行、権限 755 |
| sha256 | `a0b5dff180c3841d0432a152629740ff49821c39b307f057a85770870251dac1` |
| 設定値 | `LOCAL_KEEP_MONTHS=2`、`RETENTION_MONTHS=60`、`NAS_DELETE=yes` |
| ログ | `/var/log/log_archive.log`(追記) |

- 実行した月を当月として、当月より前の月で NAS に無いものを保管する。logbackup001 には前々月・前月・当月を残し、それより古い月は NAS の分と SHA256 が一致することを確認してから削除する(例:1月初めの実行では、12月分を保管し、10月分を削除する。11月・12月・1月が残る)
- エラーが起きた時点で終了コード 1 で止まる。NAS で一致を確認していない元のログは削除しない
- 同時に2つ動かないように `/run/log_archive.lock` でロックする。`/log_archive` がマウントされていなければ止まる
- 何も変更しない表示用のオプション:`--plan`(月ごとの扱いと保管先)、`--show-map`(ディレクトリと保管先フォルダの対応)、`--list-expired`(保管期間を過ぎた NAS のファイル)

### 10.4 実行結果

| 日付 | 内容 | 結果 |
|---|---|---|
| 2026-11-22 | log001 のログ(1回だけの手作業) | 260個(202308〜202506、6,483ファイル、合計 552M)を NAS に保管し、NAS のハッシュ値の一致(260件)を確認して元のログを削除した。log001 の `/` の使用量は 14G から 4.2G |
| 2026-11-22 22:26〜2026-11-23 0:20 | logbackup001 の初回(手動、過去分をまとめて処理) | NAS に保管 681件、logbackup001 から削除 626件、保管期間を過ぎたため NAS から削除 26件(201910〜202002)、ERROR なし。`/` の使用量は 55G から 13G |
| 2026-11-23 | Rundeck のジョブ `log-archive-1st-0800` の登録 | 次回の実行は 2026-12-01 8:00 |
| 2026-11-28 | 手動実行のあとの状態の確認 | `/log_backup` に残っているのは 202609(717個)・202610(773個)・202611 のログだけ。`--plan` の「保管して削除」は0件、「保管して残す」は55件。`/log_archive` に残っているファイルは0個。スクリプトの sha256 は 10.3 と一致。NAS の `RaspberryPi_log` に、新しく作られたフォルダ(cache001、dhcp001、humidai002、logbackup001、ntp001〜ntp004)があることを確認 |
| 2026-12-01 8:00〜8:12 | Rundeck のジョブ `log-archive-1st-0800` の初回 | 成功。202611 を NAS に保管し、202609 を NAS の分と一致を確認してから logbackup001 から削除。処理したディレクトリと月の組み合わせ 80件、保管期間を過ぎた NAS のファイルの削除 0件、ERROR なし。`/log_backup` に残っているのは 202610・202611・202612。`/` の使用量は 13G から 5.0G |

### 10.5 経緯

- 構成・アーカイブの単位・保管先フォルダの規則・スクリプト・NAS の保管期間60か月は、生成AIの案で設定を進めたもの。利用者は「承認」していないが、2026-11-23 にこのまま進めることを了承した
- 利用者の進め方は、スクリプトの作成と動作確認をしてから自動化すること。動作確認は 2026-11-22〜23 の手動実行で行った
- ジョブの実行日時(毎月1日 8:00)は生成AIの案。毎月1日の再起動・バックアップのジョブ(0:27〜7:00 起動)と、前日の月末日 23:59 の logbackup001 の再起動の後になる

## 11. ジョブの開始・成功・失敗の Zabbix への通知(2026-12-12)

### 11.1 経緯

- 利用者の要望:Rundeck で実行したジョブの実行・終了などを Zabbix に通知したい(2026-12-12)
- 方式・項目・障害の条件・設定値は、生成AIが設計したもの。利用者が承認した事項ではない

### 11.2 構成

| 場所 | 内容 |
|---|---|
| Rundeck のジョブ(61個) | 開始(onstart)・成功(onsuccess)・失敗(onfailure)のときに、通知プラグイン `ZabbixSenderNotification` を呼ぶ。定義は `vars/rundeck_jobs.yml` の `rundeck_job_notification` の1か所で、`rundeck_jobs.yml` が登録のときに全ジョブへ付ける(ジョブごとには書かない) |
| 通知プラグイン | raspberrypi-desktop の `/var/lib/rundeck/libext/ZabbixSenderNotification.groovy`(リポジトリの `files/ZabbixSenderNotification.groovy`。Rundeck 公式の Groovy 製プラグインの形式)。`/usr/bin/zabbix_sender` を呼んで値を送る。送れなかった値は送り直す(11.3) |
| 送信コマンド | raspberrypi-desktop の `zabbix-sender` 8.0.0(2026-12-19 に 7.0.32 から更新。エージェントと同じ Zabbix 公式リポジトリ)。送り先は Zabbix サーバー 192.168.200.3 の 10051 番。API のトークンは使わない |
| Zabbix 側 | 独自テンプレート Role-Rundeck を raspberrypi-desktop にリンク(03_groups_templates.md)。項目は Zabbix トラッパー、文字列、履歴 90日 |

| 項目名(キー) | 受け取る内容 | 障害 |
|---|---|---|
| Rundeck job event(`rundeck.job.event`) | 開始・成功・失敗のすべて | 下の表の2種類 |
| Rundeck job failed(`rundeck.job.failed`) | 失敗だけ | しない(失敗の履歴として残す) |

障害(2026-12-12 15時台に利用者の指摘で変更。11.7):

| 障害名 | 重要度 | 発生 | 解決 | メール |
|---|---|---|---|---|
| Rundeck job running: <グループ/ジョブ名> | 情報 | 開始を受け取ったとき | 同じジョブの成功または失敗を受け取ったとき | 送らない(メール通知は軽度の障害以上) |
| Rundeck job failed: <グループ/ジョブ名> | 軽度の障害 | 失敗を受け取ったとき | 同じジョブの成功を受け取ったとき(次に成功するまで残る) | 発生時と解決時に送る |

- どちらも、値を受け取るたびに障害を1件作り、タグ `job`(受け取った値の `job=` の部分)が同じ障害だけを解決する(Zabbix のトリガーの「タグの値が一致する障害を解決」の機能)。手動でのクローズもできる
- 障害の条件には、値を受け取ったときだけ評価される関数(find)だけを使う。時間で評価される関数(nodata など)は使わない(11.5)
- 実行中のジョブは、ダッシュボードの「現在の障害」に重要度「情報」で出て、終了すると消える。発生と解決の時刻は、「監視データ」→「障害」で表示を「ヒストリ」にすると残っている

- 送る値(1行):`event=<start|success|failure> job=<グループ/ジョブ名> id=<実行番号> status=<状態> failed_nodes=<失敗したノード>`(start には failed_nodes を付けない)
- 失敗は軽度の障害なので、04_monitoring.md 4章のメール通知(障害の発生時と解決時)の対象になる
- 項目の「許可されたホスト」は `127.0.0.1,192.168.200.3,192.168.200.4,192.168.200.26`。zabbix_sender で送るときは接続元の 192.168.200.4(raspberrypi-desktop)が必要。192.168.200.26(humidai002)と 127.0.0.1・192.168.200.3 は、Zabbix の API(history.push)で試験の値を送るためのもの(API を呼び出す側と、Zabbix の画面のサーバーの両方が照合される。Zabbix 7.0 のソースで確認)
- 画面での確認:「監視データ」→「最新データ」でホスト raspberrypi-desktop を選び、各項目の「ヒストリ」

### 11.3 運用

- ジョブを追加・変更するときは、今までどおり `vars/rundeck_jobs.yml` に書いて `rundeck_jobs.yml` を実行する。通知は自動で付く
- 通知の送信に失敗しても、ジョブの結果は変わらない(Rundeck 6.3.0 のソースで確認)。失敗は raspberrypi-desktop の `/var/log/rundeck/service.log` に記録される
- 送信に失敗した値は捨てずに送り直す(2026-12-31 に追加。生成AIの設計)
  - 経緯: raspberrypi-zabbix を再起動するジョブ(日曜と毎月1日の 1:59)では、成功の通知が Zabbix サーバーの停止中に送られて届かず、「Rundeck job running」(情報)が、同じ名称のジョブの次の通知まで残っていた(04_monitoring.md の 7.3 の 2026-12-27 の行)
  - 動き: 送る値を、発生時刻と一緒に raspberrypi-desktop の `/var/lib/rundeck/zabbix_sender_notification.spool` に1行ずつ追記し、たまっている行を古い順にまとめて送る(`zabbix_sender -z 192.168.200.3 -T -N -i <ファイル>`。1行は `"raspberrypi-desktop" <キー> <秒> <ナノ秒> "<値>"`)。送れたらファイルを空にする。Zabbix には、届いた時刻ではなく発生時刻で記録される
  - 送れなかったとき: 行を残し、30 秒おきに 20 回(10 分)まで送り直す。それでも送れなければ、次の通知(どのジョブでもよい)のときに一緒に送る。ファイルは Rundeck や raspberrypi-desktop の再起動をまたいで残る。2,000 行を超えた分は古い行から捨てる
  - 古い順にまとめて送る理由: 開始と成功が別々に送り直されて順番が入れ替わると、成功のあとに開始が届いて「Rundeck job running」が残るため(zabbix_sender の説明でも、障害の条件がある項目には時刻が増える順に送ることとされている)
  - 送り直しを別のスレッドで行う理由: Rundeck は通知をジョブの処理と同じ流れで呼ぶ(NotificationService の asyncTriggerJobNotification。別スレッドにする設定のときも 120 秒で打ち切る)ため、プラグインの中で待つとジョブの終了が遅れる(Rundeck のソースで確認)
  - zabbix_sender の終了コード 2(届いたが、Zabbix が受け付けなかった値がある)は、届いたものとして扱い、行を残さない
  - ファイルに書けないなどの異常のときは、変更前と同じく、その場で1回だけ送る
- プラグインのファイルを変えたときは `rundeck_zabbix_notify_plugin.yml` を実行する。Rundeck の再起動が入るため、毎時 05〜50 分で、実行中のジョブが無いときだけ進む(満たさないときは何も変更せずに止まる)。再起動後に Rundeck がプラグインを認識しなかった場合は、ファイルを削除して再起動し、元の状態に戻す
- 動作を確かめるときは `rundeck_zabbix_notify_test.yml` を実行する。試験用のジョブ notify-test(ntp004 で `test <オプション result の値> = ok` を実行)を登録し、失敗(result=ng)・成功(result=ok)の順に2回実行して削除する。失敗の障害とメールが出て、2回目の成功で解決する(障害は残らない)
- 通知の `configuration` の `target: zabbix` は、プラグインが使わない値。設定が空だと Rundeck が通知を処理できないため、1つ入れている(Rundeck 6.3.0 のソースで確認)
- 試験用のジョブの対象を ntp004 にしているのは、ノードの指定が無いジョブは Rundeck サーバー自身のノードで実行され、プロジェクト infra にはそのノードを登録していないため

### 11.4 実施内容(2026-12-12、利用者が humidai002 で実施)

| 時刻 | 内容 | コミット |
|---|---|---|
| 10:53〜11:25 | Role-Rundeck を登録して raspberrypi-desktop にリンク。「許可されたホスト」に API を呼び出す側を追加 | ea0c2df、257285e |
| 11:32 | raspberrypi-desktop に `zabbix-sender` を導入し、手動で1件送信して Zabbix で受け取りを確認 | f0ae0cd |
| 11:44 | 通知プラグインを配置し、`rundeckd` を再起動(11:44:48 起動)。Rundeck がプラグインを認識 | aa039b4 |
| 11:52 | 試験用のジョブで、開始・成功・失敗の値が Zabbix に届くことを確認 | fdb8a39 |
| 12:02 | 障害の条件を「解決するまで1件」に修正(11.5) | bddcd31 |
| 12:10 ごろ | 60個のジョブに通知を付けて登録(成功 60、失敗 0)。スケジュール・対象ノード・コマンドは変更なし | 39958e9 |
| 19:20 ごろ | 障害の条件を、実行中のジョブ(情報)と失敗したジョブ(軽度の障害)の2種類に変更(11.7)。変更前の障害の条件は削除 | 0e01444 |

確認結果:

| 確認した内容 | 結果 |
|---|---|
| 試験用のジョブ(12:12) | 開始2件、成功1件、失敗1件を記録。障害は 12:12:54 に1件発生し、12:23:22 に自動で解決 |
| `gps/system-restart-hourly-59`(12:59、13:59) | 開始と成功を記録 |
| `package/update-2sat-1300`(13:00) | 13:00:00 に開始、13:04:16 に成功を記録 |
| `package/update-2sat-1400`(14:00) | 14:00:01 に開始を記録(読み取り時は実行中) |
| Rundeck のログ | 通知の失敗の記録なし |
| メールの送信(Zabbix の送信記録) | 試験の障害(12:12:55)で1通、その解決(12:23:22)で1通。どちらも送信済みで、失敗・再送なし |

- メールの送信結果は、Zabbix の画面の「レポート」→「アクションログ」、または Zabbix の API(alert.get)で確認できる。確認できるのは、Zabbix が Gmail のサーバーへ送信できたかどうかまで

### 11.5 生成AIの誤りと修正

- 「許可されたホスト」の不足:最初は Zabbix の画面のサーバーの IP アドレスだけを入れたため、humidai002 から API(history.push)で送った試験の値が拒否された。API を呼び出す側の IP アドレスも必要だった(257285e で修正)
- 送り方の変更:最初は Rundeck の HTTP 通知プラグインで Zabbix の API へ送る案を示したが、API のトークンを全ジョブの定義(公開リポジトリ)に平文で書く必要があったため、zabbix_sender に変更した。HTTP 通知プラグインは Rundeck 6.3.0 に同梱されていない
- 障害が 30 秒ごとに作られた:障害の条件に `nodata()` を使い、あわせて「評価のたびに障害を作る」設定(type: MULTIPLE)を付けたため、11:52:09 から 12:01:52 まで 30 秒ごとに障害が作られ(発生時刻からの計算で 21件)、障害のメール 21通と、解決のメール 21通が送られた(Zabbix の送信記録で確認。すべて送信済み)。12:02 に「解決するまで1件」に直し、自動で解決するまでの時間を1日から10分に変えた(bddcd31)。作られた障害は 12:02:22 にすべて解決した。`nodata()` は 30 秒ごとに評価されるため、type: MULTIPLE と組み合わせない
- 貼り付けられない長さのコマンドを示した:障害の条件の変更(11.7)のパッチを humidai002 の /tmp に作るコマンドを 11,368 文字の1行で示し、利用者が Teraterm に貼り付けられなかった(それまでに貼り付けられた最長は 7,230 文字)。約 2,300 文字のコマンド5つに分け、つないでからハッシュ値を照合する形に直した

### 11.6 制約と未確認事項

- raspberrypi-zabbix を再起動するジョブ(`flag-reboot-sun-0158`、`flag-reboot-1st-0158`)は、ジョブが終わる時点で Zabbix サーバーが再起動中のため、成功の通知が届かないことがある(開始の通知は届く)。実際の動きは未確認
- Rundeck が止まっている間(raspberrypi-desktop の月末日 21:59 の再起動など)は、ジョブが起動しないため通知も無い。起動しなかったことは Zabbix では検知しない
- 対象ノードを再起動するジョブ(`flag-reboot-*`、`reboot-*`)の成功・失敗の通知の実際の内容は未確認(最初の実行は 2026-12-12 23:15 以降)
- 終了(成功・失敗)の通知が届かなかったジョブは、「Rundeck job running」が残る。同じジョブの次の終了の通知で解決する。それまでに消すときは、Zabbix の画面で手動でクローズする
- 失敗したジョブを定義から削除した場合など、次の成功が来ないときは、「Rundeck job failed」を手動でクローズする

### 11.7 障害の条件の変更(2026-12-12。利用者の指摘は 15時台、適用は 19:20 ごろ)

- 利用者の指摘:失敗が Zabbix の画面に出ていない(10分で自動で解決する設定のため)。起動・終了も情報レベルで通知してほしい(出す先は Zabbix の画面だけ。メールは送らない)
- 変更前:失敗だけを障害にし、10分間、次の失敗が無ければ自動で解決していた(項目 `rundeck.job.failed` の障害「Rundeck job failed」)
- 変更後:11.2 の2種類の障害。失敗は、同じジョブが次に成功するまで画面に残る。実行中のジョブは、情報として画面に出る
- 障害の作り方・解決の仕方は生成AIが設計したもの。Zabbix 7.0 のソース(トリガーの値は、未解決の障害が残っている間は「障害」のままになること)と公式マニュアル(タグの値による解決)で確認した

適用と確認の結果(利用者が humidai002 で実施。照合は生成AI):

| 確認した内容 | 結果 |
|---|---|
| テンプレートの登録(`zabbix_templates.yml`) | 1回目は Role-Rundeck だけが変更、2回目は変更なし |
| 障害の条件 | 「Rundeck job running」(情報)と「Rundeck job failed」(軽度の障害)の2つ。変更前の条件は削除された |
| 試験用のジョブ(`rundeck_zabbix_notify_test.yml`) | 1回目は失敗、2回目は成功(想定どおり)。通知の失敗の記録なし。試験後のジョブ数 60、試験用のジョブの残り 0 |
| メールの送信(Zabbix の送信記録) | 失敗の発生(19:23:56)で1通、その解決(19:24:04)で1通。どちらも送信済みで、失敗・再送なし。実行中のジョブ(情報)のメールは無し |
| ダッシュボード Global view(19:33 に API で読み取り) | 「現在の障害」「重要度別の障害数」とも重要度の絞り込みは無く、情報の障害も表示・集計される。「現在の障害」が表示するのは未解決の障害だけで、タグは3個まで表示する |
| 実際のジョブ `gps/system-restart-hourly-59`(19:59) | 19:59:00 に「Rundeck job running: gps/system-restart-hourly-59」が発生し、19:59:01 に解決 |

試験用のジョブでの障害の発生と解決:

| 時刻 | 出来事 | Zabbix の記録 |
|---|---|---|
| 19:23:53 | 1回目を開始 | 「Rundeck job running: test/notify-test」(情報)が発生 |
| 19:23:55 | 1回目が失敗 | 上の running が解決し、「Rundeck job failed: test/notify-test」(軽度の障害)が発生 |
| 19:24:02 | 2回目を開始 | running が発生(failed は残ったまま) |
| 19:24:03 | 2回目が成功 | running と failed の両方が解決 |

- 変更前の条件で記録された障害(11:52〜12:23)は、条件の削除に伴って Zabbix から消える(Zabbix 7.0 のソースで確認。削除した条件の障害の記録は、Zabbix が後から自動で消す)。内容は 11.4・11.5 に残している
- 実際のジョブの失敗での動きは未確認(適用後に失敗したジョブが無いため)。確認したのは試験用のジョブの失敗だけ

### 11.8 Zabbix 8.0 での確認(2026-12-19)

- Zabbix サーバーを 8.0.0 に更新したあと(zabbix-sender は 7.0.32 のまま)、10:59 の `gps/system-restart-hourly-59` で「Rundeck job running」が 10:59:00 に発生し、解決した
- zabbix-sender を 8.0.0 に更新したあと、試験用のジョブ(`rundeck_zabbix_notify_test.yml`)で、11:36:18 に running が発生・解決、11:36:21 に「Rundeck job failed: test/notify-test」(軽度の障害)が発生、11:36:28 の2回目の開始で running が発生、成功で running と failed の両方が解決した。障害の条件(11.2)は 8.0 でも同じ動きをする
- 開始・終了の一覧は、ダッシュボードの「Rundeck ジョブの履歴」で見られる(04_monitoring.md の 5.2)
- 実際のジョブの失敗での動きは、引き続き未確認(失敗したジョブが無いため)

## 12. ジョブの名称の変更(2026-12-27)

利用者の指摘「ジョブの名称が分かりづらい」を受けて、ジョブの名前・グループ・説明文を日本語に変えた(名前の形は生成AIの設計)。
1章〜11章と、ほかの設計書・playbook のコメントに出てくるジョブ名は、変更前の名前のまま残している。下の対応表で読み替える。

### 12.1 名前の規則

- 名前: `<処理>_<実施日>_<時刻>_<対象のサーバー>`。空白と `/` は使わない(Zabbix の Role-Rundeck が、通知の `job=` の値を空白までで切り出すため)
- 時刻: 再起動のジョブは、ジョブの起動時刻ではなく、stop.sh reboot を実行する時刻
- 実施日「第2・第4土曜の翌日」: 毎週日曜に起動し、9〜15日・23〜29日だけ処理を行うジョブ(条件はジョブの説明文と vars/rundeck_jobs.yml)
- 対象のサーバー: 処理の対象。NFS ブートのサーバーのバックアップは、実行するノード(backup001)ではなく、バックアップされるサーバー
- グループ: package→パッケージ更新、reboot→定期再起動、backup→バックアップ、dns→DNS、gps→GPS、pihole→Pi-hole
- 変えていないもの: uuid、実行する日時、対象のノード、コマンド。ジョブは uuid で更新されるので、実行の履歴は引き継がれる
- Rundeck のジョブ名は `/` 以外の文字を使える(Rundeck の SharedJobConstraints の jobName の制約)。Rundeck のプログラムの LANG は ja_JP.UTF-8、データベース rundeck は UTF8(2026-12-27 に読み取り)

### 12.2 対応表(61個)

2026-12-27 の追記: dhcp001b を NFS ブートに移したため、`バックアップ/バックアップ_毎月1日_05:00_dhcp001b`(dhcp001b 自身で backup_file.sh)を、`バックアップ/バックアップ_毎月1日_06:00_dhcp001b`(backup001 上で `backup_file_nfs.sh dhcp001`、記録は backup001 の /var/log/backup_file_dhcp001.log)に変えた。uuid は同じ。7.4 の表の `backup-1st-0500` の行と、下の表の `backup/backup-1st-0500` の行は、この変更の前の内容(docs/design/08_nfs_boot.md の 7章)

2026-12-31 の追記: wap001b を NFS ブートに移したため、`定期再起動/再起動_第2土曜_23:59_wap001b`・`再起動_第4土曜_23:59_wap001b`・`再起動_月末日_23:59_wap001b` を削除し、`再起動_第2・第4土曜の翌日_00:59_ntp001,dns001b`・`再起動_毎月1日_00:59_ntp001,dns001b` の対象に wap001b を加えた(名前の末尾は `ntp001,dns001b,wap001b`)。`バックアップ/バックアップ_毎月1日_01:00_gps001b,wap001b` は `バックアップ_毎月1日_01:00_gps001b` に変え、`バックアップ_毎月1日_11:00_wap001b`(backup001 上で `backup_file_nfs.sh wap001`)を加えた。下の表は、この変更の前の内容(docs/design/08_nfs_boot.md の 8章)

2027-01-01 の追記: `バックアップ/バックアップ_毎月1日_06:00_dhcp001b` を `バックアップ/バックアップ_毎月1日_06:30_dhcp001b` に変えた(実行は毎月1日 6:30。uuid、対象のノード、コマンドは同じ)。理由は 13章と、docs/design/04_monitoring.md の 7.3 の 2027-01-01 の行

| 変更前(グループ/名前) | 変更後(グループ/名前) |
|---|---|
| package/update-2sat-1500 | パッケージ更新/定期更新_第2土曜_15:00_ntp001,ntp002,ntp003,dhcp001b |
| package/update-4sat-1500 | パッケージ更新/定期更新_第4土曜_15:00_ntp001,ntp002,ntp003,dhcp001b |
| package/fullupdate-eom-1500 | パッケージ更新/アップグレード_月末日_15:00_ntp001,ntp002,ntp003,dhcp001b |
| package/update-2sat-1600 | パッケージ更新/定期更新_第2土曜_16:00_ntp004,web001b,web002b |
| package/update-4sat-1600 | パッケージ更新/定期更新_第4土曜_16:00_ntp004,web001b,web002b |
| package/fullupdate-eom-1600 | パッケージ更新/アップグレード_月末日_16:00_ntp004,web001b,web002b |
| reboot/flag-reboot-sun-0058 | 定期再起動/再起動_第2・第4土曜の翌日_00:59_ntp001,dns001b |
| reboot/flag-reboot-sun-0158 | 定期再起動/再起動_第2・第4土曜の翌日_01:59_ntp002,raspberrypi-zabbix,dns002b |
| reboot/flag-reboot-sun-0258 | 定期再起動/再起動_第2・第4土曜の翌日_02:59_ntp003,cache001b |
| reboot/flag-reboot-sun-0358 | 定期再起動/再起動_第2・第4土曜の翌日_03:59_ntp004,web001b,web002b,dhcp001b |
| reboot/flag-reboot-1st-0058 | 定期再起動/再起動_毎月1日_00:59_ntp001,dns001b |
| reboot/flag-reboot-1st-0158 | 定期再起動/再起動_毎月1日_01:59_ntp002,raspberrypi-zabbix,dns002b |
| reboot/flag-reboot-1st-0258 | 定期再起動/再起動_毎月1日_02:59_ntp003,cache001b |
| reboot/flag-reboot-1st-0358 | 定期再起動/再起動_毎月1日_03:59_ntp004,web001b,web002b,dhcp001b |
| backup/backup-nfs-ntp002-1st-0330 | バックアップ/バックアップ_毎月1日_03:30_ntp002 |
| backup/backup-nfs-ntp003-1st-0400 | バックアップ/バックアップ_毎月1日_04:00_ntp003 |
| backup/backup-nfs-web001-1st-0500 | バックアップ/バックアップ_毎月1日_05:00_web001b |
| backup/backup-nfs-web002-1st-0530 | バックアップ/バックアップ_毎月1日_05:30_web002b |
| backup/backup-nfs-ntp004-1st-0430 | バックアップ/バックアップ_毎月1日_04:30_ntp004 |
| backup/backup-1st-0200 | バックアップ/バックアップ_毎月1日_02:00_ntp001,dns001b |
| package/update-2sat-1200 | パッケージ更新/定期更新_第2土曜_12:00_gps001b,wap001b,backup001 |
| package/update-4sat-1200 | パッケージ更新/定期更新_第4土曜_12:00_gps001b,wap001b,backup001 |
| package/fullupdate-eom-1200 | パッケージ更新/アップグレード_月末日_12:00_gps001b,wap001b,backup001 |
| package/update-2sat-1300 | パッケージ更新/定期更新_第2土曜_13:00_dns001b,dns002b |
| package/update-4sat-1300 | パッケージ更新/定期更新_第4土曜_13:00_dns001b,dns002b |
| package/fullupdate-eom-1300 | パッケージ更新/アップグレード_月末日_13:00_dns001b,dns002b |
| package/update-2sat-1400 | パッケージ更新/定期更新_第2土曜_14:00_raspberrypi-zabbix,cache001b |
| package/update-4sat-1400 | パッケージ更新/定期更新_第4土曜_14:00_raspberrypi-zabbix,cache001b |
| package/fullupdate-eom-1400 | パッケージ更新/アップグレード_月末日_14:00_raspberrypi-zabbix,cache001b |
| reboot/flag-reboot-2sat-2315 | 定期再起動/再起動_第2土曜_23:20_gps001b |
| reboot/reboot-4sat-2320 | 定期再起動/再起動_第4土曜_23:20_gps001b |
| reboot/flag-reboot-eom-2315 | 定期再起動/再起動_月末日_23:20_gps001b |
| backup/backup-1st-0100 | バックアップ/バックアップ_毎月1日_01:00_gps001b,wap001b |
| backup/backup-1st-0300 | バックアップ/バックアップ_毎月1日_03:00_raspberrypi-zabbix,dns002b |
| backup/backup-1st-0400 | バックアップ/バックアップ_毎月1日_04:00_cache001b |
| reboot/flag-reboot-2sat-2328 | 定期再起動/再起動_第2土曜_23:29_backup001 |
| reboot/reboot-4sat-2329 | 定期再起動/再起動_第4土曜_23:29_backup001 |
| reboot/flag-reboot-eom-2328 | 定期再起動/再起動_月末日_23:29_backup001 |
| reboot/flag-reboot-2sat-2358 | 定期再起動/再起動_第2土曜_23:59_wap001b |
| reboot/reboot-4sat-2359 | 定期再起動/再起動_第4土曜_23:59_wap001b |
| reboot/flag-reboot-eom-2358 | 定期再起動/再起動_月末日_23:59_wap001b |
| reboot/flag-reboot-eom-2358-logbackup001 | 定期再起動/再起動_月末日_23:59_logbackup001 |
| backup/backup-1st-0150 | バックアップ/バックアップ_毎月1日_01:50_backup001 |
| backup/backup-1st-0500 | バックアップ/バックアップ_毎月1日_05:00_dhcp001b |
| package/update-2sat-1700 | パッケージ更新/定期更新_第2土曜_17:00_nas001b |
| package/update-4sat-1700 | パッケージ更新/定期更新_第4土曜_17:00_nas001b |
| package/fullupdate-eom-1700 | パッケージ更新/アップグレード_月末日_17:00_nas001b |
| package/update-2sat-1800 | パッケージ更新/定期更新_第2土曜_18:00_proxy001b |
| package/update-4sat-1800 | パッケージ更新/定期更新_第4土曜_18:00_proxy001b |
| package/fullupdate-eom-1800 | パッケージ更新/アップグレード_月末日_18:00_proxy001b |
| reboot/flag-reboot-sun-0028 | 定期再起動/再起動_第2・第4土曜の翌日_00:29_nas001b |
| reboot/flag-reboot-1st-0028 | 定期再起動/再起動_毎月1日_00:29_nas001b |
| reboot/flag-reboot-sun-0558 | 定期再起動/再起動_第2・第4土曜の翌日_05:59_proxy001b |
| reboot/flag-reboot-1st-0558 | 定期再起動/再起動_毎月1日_05:59_proxy001b |
| backup/backup-1st-0600 | バックアップ/バックアップ_毎月1日_06:00_nas001b |
| backup/backup-1st-0700 | バックアップ/バックアップ_毎月1日_07:00_proxy001b |
| backup/log-archive-1st-0800 | バックアップ/ログアーカイブ_毎月1日_08:00_logbackup001 |
| dns/roothints-sat-2359 | DNS/ルートヒント更新_毎週土曜_23:59_dns001b |
| dns/roothints-sun-2359 | DNS/ルートヒント更新_毎週日曜_23:59_dns002b |
| gps/system-restart-hourly-59 | GPS/GPS定期処理_毎時59分_gps001b |
| pihole/pihole-update-1st-0305 | Pi-hole/Pi-hole本体更新_毎月1日_03:05_cache001b |

## 13. バックアップのスクリプトの変更(2027-01-01)

backup_file.sh(各サーバーで実行)と backup_file_nfs.sh(backup001 で実行)は、nas001b の /usr/local/script(実体は /nfs/script)にあり、リポジトリには無い。2027-01-01 の NFS の停止(docs/design/04_monitoring.md の 7.3)の対応で、2本を変更した。変更の内容は生成AIが作り、利用者が nas001b で sed で書き換えた。

### 13.1 変更の内容

| スクリプト | 変更前の行 | 変更後 | 理由 |
|---|---|---|---|
| backup_file.sh | 25行目 `mount -t nfs … 192.168.200.7:$BK_DIR $BK_DIR`、235行目 `umount $BK_DIR`(どちらもホスト名の条件なし) | `"$HOSTNAME" != "nas001"` のときだけ実行する | nas001b が自分自身の /backup を NFS でマウントしないようにする。/backup は nas001b 本体のディレクトリで、書き込み先は変わらない |
| backup_file.sh | 49行目 `BK_DIR4="/nfs/backup"` のあとに行なし | `if [ "$HOSTNAME" = "nas001" ]; then BK_DIR4=$BK_DIR3; fi` を追加 | nas001 は /nfs2/backup を /nfs/backup にマウントしないため、tar.gz が /nfs/backup(sdb1 上のディレクトリ)に作られていた。ほかのサーバーと同じ /nfs2/backup に作る |
| 2本とも | `cp -p …/etc/network/interfaces* $BK_DIR2` | interfaces か interfaces.d があるときだけ `cp -rp` | 無いサーバーで「stat できません」が出ていた |
| 2本とも | `cp -p …/etc/modules* $BK_DIR2` | `cp -rp …/etc/modules* $BK_DIR2` | /etc/modules-load.d が「-r が指定されていません」で取得されていなかった |
| 2本とも | /etc/apt/apt.conf があるときだけ `cp -p …/etc/apt/apt.conf* $BK_DIR2` | /etc/apt があれば `cp -rp …/etc/apt/apt.conf* $BK_DIR2` | /etc/apt/apt.conf.d が取得されていなかった。apt.conf が無いサーバー(raspberrypi-desktop は /etc/apt/apt.conf.d/99proxy.conf)では何も取得されていなかった |
| 2本とも | `tar cvzf <出力先> $BK_DIR2` | `tar cvzf <出力先> -C / ${BK_DIR2#/}` | tar の通知(メンバ名から先頭の / を取り除きます)を出さない。tar.gz の中の名前は変更前と同じ(backup/<名前>/bk_<日付>/…) |

- 変更前のコピー: backup_file.sh.bk20270101(sha256 10d98554392d56ccc542c55b08c25a4f6f1fab8d7ba2ae558a973565db26b433)、backup_file_nfs.sh.bk20270101(sha256 15751acf1465c96c08fafd94127d563a356bc95aaab6660fcd0ecdb19d260e7d)。どちらも 2026-11-10 の改修版
- 変更後: backup_file.sh は sha256 c09dca857bb3a42d1ad8f5800812419ee7e722d858a298f98f8f4caf13f47b97(6,350 バイト)、backup_file_nfs.sh は sha256 431478a9b4310d4ee8fdefff9bab5fd8f32dbad33e36d52b10fea2b4a2eb7d2d(5,573 バイト)
- 2本とも常に `exit 0` で終わる(変更していない)。スクリプトの中の失敗は Rundeck の実行ログに出るだけで、ジョブは成功になり、Zabbix には出ない
- ログの表示の違い: tar の一覧のパスの先頭の `/` が無くなる。nas001 の最後の df の一覧に `192.168.200.7:/backup` の行が出ない

### 13.2 結果(2027-01-01、nas001b)

- 変更後の backup_file.sh を nas001b で実行(10:08)。エラー表示なし。NFS のマウントは残らない。/nfs2/backup/backup_nas001_20270101.tar.gz(133,324 バイト)ができた。modules-load.d と apt.conf.d が取得された
- /nfs/backup にあった nas001 の tar.gz 9個(backup_nas001_20260501〜20270101)を /nfs2/backup に移した。/nfs/backup に残っているディレクトリ backup と backup_nfs_web001_20240615.tar.gz は、nas001 の分ではないため変更していない
- 変更後の backup_file_nfs.sh の初回実行(2027-01-01 11:00 の「バックアップ_毎月1日_11:00_wap001b」、実行 9249): succeeded。実行ログは 0 行で、cp・tar・mount・umount のエラー表示は無い
- nas001b 以外での変更後の backup_file.sh の実行(2027-01-01 14:14〜14:17。次の自動実行を待たずに実行した): Rundeck の6個のジョブ(gps001b、backup001、ntp001・dns001b、raspberrypi-zabbix・dns002b、cache001b、proxy001b。実行 9265・9269・9273・9277・9281・9285)は succeeded で、実行ログは 0 行。raspberrypi-desktop(root の crontab と同じコマンドを手で実行)は cp のエラー表示が4行(13.3)。どれも /nfs2/backup に 20270101 の tar.gz ができた

### 13.3 2回目の変更(2027-01-01 14:52)

無いファイルを、有無を確かめずにコピーしていた5行を、あるときだけコピーする形に変えた(変更の内容は生成AIが作り、利用者が humidai002 から ansible で nas001b に適用)。ファイルがあるサーバーでは今までと同じコピーが動き、tar.gz の中身は変わらない。

| スクリプト | 変更前の行 | 変更後 | エラー表示が出ていたサーバー |
|---|---|---|---|
| backup_file.sh | 67・68行目 `cp -p /boot/config.txt* …`・`cp -p /boot/cmdline.txt* …`(/boot/firmware が無いときに動く行) | `if ls <パターン> > /dev/null 2>&1; then cp -p …; fi` | raspberrypi-desktop(/boot/firmware も /boot/config.txt も無い) |
| backup_file.sh | 75行目 `cp -p /lib/systemd/system/chrony.service* …` | 同じ形 | raspberrypi-desktop |
| backup_file.sh | 92行目 `cp -p /etc/rc.local* …` | 同じ形 | raspberrypi-desktop |
| backup_file_nfs.sh | 120行目 `cp -p $NFS_DIR/var/spool/cron/crontabs/root $BK_DIR2/crontablist` | `if [ -e $NFS_DIR/var/spool/cron/crontabs/root ]; then …; fi` | ntp004(root の crontab のファイルが無い) |

- 変更前のコピー: backup_file.sh.bk20270101_2(6,350 バイト)、backup_file_nfs.sh.bk20270101_2(5,573 バイト)。13.1 の変更後の状態
- 変更後: backup_file.sh は sha256 fade0be2c66507b7522dd9c8ce91002338c6c2c4cf7d0df780e89012aee407eb(6,569 バイト)、backup_file_nfs.sh は sha256 3a67d7bc47facaac40918dbcddb9c32b908f39f30eb11dab64ce8223c5652dd3(5,631 バイト)
- 結果: raspberrypi-desktop の再実行はエラー表示なし。「バックアップ_毎月1日_04:30_ntp004」の再実行(実行 9963)は succeeded で、実行ログは 0 行
