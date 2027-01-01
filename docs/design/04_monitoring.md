# 監視内容

## 1. 監視項目の実施状況

| 監視項目 | 方法 |
|---|---|
| 死活(ICMP) | ICMP Ping(backup001 は ICMP-backup001、ネットワーク機器は Network Generic Device by SNMP) |
| リソース(CPU、メモリ、ディスク等) | Linux by Zabbix agent / Windows by Zabbix agent、NVR510・NVR500 は Net-Yamaha-RT |
| プロセス・サービス | Role-*、Time-*、Base-rc-local、Base-nfs-script・Base-nfs-mount(/nfs/script のマウント)。proxyvm001b は Windows by Zabbix agent のサービス自動検出 |
| ログ・メッセージ | Base-Linux、Base-Windows(本書 2章) |
| メンテナンス期間 | gps001b-reboot、定期再起動の時間帯 10件、定期パッケージ更新のあとの検知 1件、proxyvm001b のメモリ・CPU の検知 1件(本書 3章) |
| Rundeck のジョブ | 開始・成功・失敗を Role-Rundeck(raspberrypi-desktop)で受け取る。実行中のジョブは情報、失敗したジョブは軽度の障害として表示する(06_rundeck.md 11章) |
| ネットワーク機器(SNMP) | NVR510、NVR500、WLX212。CPU・メモリ使用率は Net-Yamaha-RT(NVR510・NVR500)、インターフェースは Net-Yamaha-IF(3台。本書 7.2 の 2026-11-28・11-29 の行) |
| 通知 | 軽度の障害以上をメールで送る(本書 4章)。警告以下はダッシュボードで確認する(本書 5章) |

## 2. ログ監視

- 定義: roles/zabbix_templates/defaults/main.yml(zabbix_log_include、zabbix_log_regexp、zabbix_log_exclude、zabbix_eventlog_severity、zabbix_eventlog_exclude、zabbix_log_window)
- エージェントの Active チェックで収集する

| 対象 | テンプレート | 収集する内容 |
|---|---|---|
| Linux: /var/log/syslog、/var/log/messages | Base-Linux | 正規表現 `(?i)(error\|fail\|crit\|panic\|alert\|emerg\|に失敗しました\|NTP同期失敗\|seems to be down\|is still down)` に一致する行(大文字小文字を区別しない)。ただし 2.1 の外す行を除く |
| Windows: イベントログ System、Application | Base-Windows | レベルが Error、Critical のもの。ただし 2.1 の外す行を除く |

- 収集条件は zabbix_log_include。英語の6語に、利用者のスクリプトが logger で記録する失敗のメッセージ4種類を 2026-12-01 に足した(7.2)。zabbix_log_regexp(6語)は項目の UUID の元なので変更しない
- 収集条件の6語、サービス監視の対象(役割別テンプレートの units)、NW 機器の SNMP 監視の方針(SNMPv2c・読み出し専用・トラップなし)は、構築時に生成AIが設計したもので、利用者が決めた事項ではない
- 収集した時点で障害(Log message detected)とする
- 10分間(zabbix_log_window: 10m)新しい行が無ければ、障害は自動で解決する
- Linux のログ監視の項目は maxdelay を 600 秒にしている(zabbix_log_maxdelay。2026-12-26 に追加。生成AIの案で、行うかどうかを利用者に確認し、回答は「行う」)。収集が 600 秒より遅れると、エージェントは古い行を飛ばして新しい行を先に処理する。飛ばした行は Zabbix に保存されないが、ホストのログファイルには残る。飛ばしたときは、エージェントのログに「skipping … bytes … to meet maxdelay」が記録される。Windows のイベントログの項目には maxdelay が無いため、変更していない
- Zabbix server(raspberrypi-zabbix)もログ監視の対象に含める
- ログを読むため、zabbix ユーザーを adm グループに追加している(zabbix_agent.yml)
- NFS ブートのホストは、NFS サーバー(nas001b)側の設定で zabbix ユーザーがログを読めるようにしている(zabbix_nfs.yml)

### 2.1 ログ監視から外す行

- 調べた結果、対応が不要と判断した行は、Zabbix のグローバル正規表現(管理 > 一般設定 > 正規表現)で収集の対象から外す。OS・アプリ側の設定は変更しない
- 外す行の一覧は roles/zabbix_templates/defaults/main.yml の zabbix_log_exclude(Linux)、zabbix_eventlog_exclude(Windows)。1行ごとに何の行かをコメントで書く
- 一覧を変更したら ansible-playbook zabbix_templates.yml を実行する(項目のキーは変わらない)

| グローバル正規表現 | 式 | 参照する項目のキー |
|---|---|---|
| Log-Linux | zabbix_log_include(結果が TRUE)と、zabbix_log_exclude の各行(結果が FALSE) | `log[/var/log/syslog,@Log-Linux,,,skip,,600]`、`log[/var/log/messages,@Log-Linux,,,skip,,600]` |
| Eventlog-Windows | zabbix_eventlog_exclude の各行(結果が FALSE) | `eventlog[System,@Eventlog-Windows,"Error\|Critical",,,,skip]`、`eventlog[Application,@Eventlog-Windows,"Error\|Critical",,,,skip]` |

- すべての式を満たした行だけが収集される(Zabbix の仕様)。大文字小文字は区別しない
- 項目の uuid は、グローバル正規表現に替える前のキーから生成した値のままにしている(同じ項目として更新され、履歴が残る)

## 3. メンテナンス期間

- 定義: zabbix_maintenance.yml(ロール zabbix_maintenance、community.zabbix.zabbix_maintenance)

### 3.1 gps001b-reboot

gps001b の定期運用(OS 再起動と gpsd 停止)の時間帯に障害を抑制する。

| 項目 | 設定 |
|---|---|
| 対象 | gps001b |
| データ収集 | あり |
| 開始時刻・期間 | 23:15 から 2時間 |
| 有効期間 | 2026-10-01 00:00 〜 2037-12-31 00:00 |
| 期間 | 毎月第2週土曜、毎月第4週土曜、31日(1・3・5・7・8・10・12月)、30日(4・6・9・11月)、28日(2月)、29日(2月) |

- gps001b の定期運用: 第2土曜・第4土曜・毎月の末日(曜日問わず)の 23:20 に OS 再起動 → 翌 0:00 に OS 再起動 → 翌 1:00 に gpsd 起動(その間 gpsd 停止)
- Zabbix には「末日」の指定が無いため、月ごとの日数で指定している。うるう年は2月28日も対象になる

### 3.2 定期再起動の時間帯(2026-12-02 に登録。生成AIの設計)

目的: 定期再起動のたびに出る検知(has been restarted、Service … is not active、UDP port 123 is not listening、wap001b の Interface usb0: Link down)は、予定どおりの動きで、対応が要らない。Zabbix は予定された再起動かどうかを知らないため、毎回、障害として画面に出していた。予定の時間帯を Zabbix に登録して、予定どおりの検知は画面に出さず、予定外の再起動などだけが画面に出るようにする(gps001b-reboot と同じ方式)。

| メンテナンス名 | 時間帯 | 日 | 対象 |
|---|---|---|---|
| reboot-sun-1st-0027 | 0:27 から 25分 | 毎週日曜、毎月1日 | nas001b、ntp002、ntp003、ntp004、web001b、web002b、dhcp001b、wap001b、backup001(dhcp001b は 2026-12-27、wap001b・backup001 は 2026-12-31 に追加) |
| reboot-sun-1st-0057 | 0:57 から 20分 | 毎週日曜、毎月1日 | ntp001、dns001b、wap001b(2026-12-31 に追加) |
| reboot-sun-1st-0157 | 1:57 から 20分 | 毎週日曜、毎月1日 | ntp002、Zabbix server(raspberrypi-zabbix)、dns002b |
| reboot-sun-1st-0257 | 2:57 から 20分 | 毎週日曜、毎月1日 | ntp003、cache001b、dns001b、dns002b(cache001b の再起動中に named の query failed (timed out) が出る。2026-12-13 に追加) |
| reboot-sun-1st-0357 | 3:57 から 20分 | 毎週日曜、毎月1日 | ntp004、web001b、web002b、dhcp001b |
| reboot-sun-1st-0557 | 5:57 から 20分 | 毎週日曜、毎月1日 | proxy001b |
| reboot-sat-eom-2327 | 23:27 から 20分 | 第2土曜、第4土曜、月末日 | backup001、wap001b(backup001 の再起動で usb0 が Link down になる) |
| reboot-eom-2357 | 23:57 から 20分 | 月末日 | logbackup001 |
| reboot-eom-2157 | 21:57 から 20分 | 月末日 | raspberrypi-desktop |

- データ収集あり。時間帯の中も障害の判定と記録は続き、画面(ダッシュボード、障害の一覧)に出なくなる。出したいときは「Show suppressed problems」を選ぶ
- 時間帯の中は、そのホストのすべての障害が画面に出ない(再起動に関係するものだけに絞っていない)
- 対象ホストと時刻は、vars/rundeck_jobs.yml の再起動のジョブと、raspberrypi-desktop の /etc/crontab(月末日 21:59)に合わせている。再起動の時刻・対象を変えたときは、roles/zabbix_maintenance/defaults/main.yml も合わせて変更する
- 日曜の再起動は 9〜15日・23〜29日の日曜だけだが、Zabbix の毎月の指定は「日にち」か「第何週の何曜日」のどちらかで、その指定ができないため、毎週日曜で登録している(再起動の無い日曜にも同じ時間帯が抑止される)
- 時間帯の長さは、再起動の2分前から、起動後 10 分の「has been restarted」の自動解決まで(20分。nas001b の回は、NFS ブートのホスト(2026-12-27 から dhcp001b を加えた6台)の再起動を含めて 25分)
- (2027-01-02 から 3.3 で抑止)パッケージ更新のあとの「Number of installed packages has been changed」(約12時間で自動解決)と「Operating system description has changed」(最長1日で自動解決。2026-12-13 訂正:標準テンプレートは、この項目の値が変わらない間、1日に1回だけ保存するため)は抑止していない
- 有効期間は 2026-12-01 00:00 〜 2037-12-31 00:00
- 2026-12-13 の追加(生成AIの設計): reboot-sun-1st-0257 の対象に dns001b・dns002b を加えた。dns001b・dns002b の named は問い合わせをすべて cache001b の unbound に転送する(forward only)ため、cache001b の再起動で unbound が止まっている約20秒(12/1・12/13 とも 2:59:20〜2:59:40)に端末から問い合わせが来ると、named が query failed (timed out) を記録する(12/13 2:59:43 に dns001b で1行。Zabbix の収集は 3:00:21)。根本解決ではない(cache001b が1台であることによる動きで、名前解決の構成は変更していない)。この時間帯は dns001b・dns002b のすべての障害が画面に出ない
- 2026-12-13 の訂正: この節の見出しなどに「2026-12-02 に利用者が承認」と書いていたが、利用者は承認していない(利用者の指摘)。メンテナンス期間の対象・時間帯・登録方法は、すべて生成AIの設計である
- 2026-12-13 の確認(効いていたか): 12/12 23:35 と 12/13 1:05 に予定していた自動の読み取り(humidai002 の cron)は実行されなかった(1:05 の時点で crontab に行が無かった。理由は不明)。代わりに、Zabbix のメールの送信記録(API の event.get の selectAlerts)で照合した。12/12 12:23〜12/13 08:45 の「軽度の障害」以上 25件のうち、時間帯の中の 20件(gps001b-reboot、reboot-sat-eom-2327・2357、reboot-sun-1st-0027・0057・0257・0357・0557)はメールが 0通、時間帯の外の 5件は各 1通(送信済み)で、第2土曜の指定と毎週日曜の指定は効いていた。reboot-sun-1st-0157 は、時間帯の中に「軽度の障害」が出なかったため照合できていない。第4土曜・月末日・毎月1日の指定は未確認(個別の照合は予定していない)。定期再起動の検知は、すべて時間帯の中で解決した(最も遅い解決は web002b の 4:10:30 と proxy001b の 6:10:17)

### 3.3 定期パッケージ更新のあとの検知(2027-01-02 に登録。生成AIの設計)

目的: 定期パッケージ更新のあとに出て、時間がたつと自動で消える2種類の検知(標準テンプレート Linux by Zabbix agent の「Number of installed packages has been changed」(警告)と「Operating system description has changed」(情報))は、予定どおりの動きで、対応が要らない。予定の時間帯は画面に出さない(利用者の 2027-01-02 の依頼)。

| 項目 | 設定 |
|---|---|
| メンテナンス名 | pkgupdate-sat-eom-1155 |
| 対象 | パッケージ更新のジョブ(vars/rundeck_jobs.yml)の16台(gps001b、wap001b、backup001、dns001b、dns002b、Zabbix server、cache001b、ntp001〜ntp004、dhcp001b、web001b、web002b、nas001b、proxy001b)と raspberrypi-desktop(/etc/crontab、月末日 20:00) |
| データ収集 | あり |
| 抑止する障害 | タグ component: os(値が一致)の付いた障害だけ |
| 時間帯 | 第2土曜・第4土曜・月末日の 11:55 から 45時間(翌々日の 8:55 まで) |
| 有効期間 | 2027-01-01 00:00 〜 2037-12-31 00:00 |

- タグ component: os は、標準テンプレート(8.0)の項目「Number of installed packages」「Operating system」「Operating system architecture」に付いている。このうち障害の条件があるのは前の2つだけ。独自テンプレートには、このタグは無い。2026-12-26 0:00〜2027-01-02 0:18 の障害(実機の API)でも、このタグが付いていたのはこの2種類だけだった
- 時間帯の中でも、同じホストのほかの障害(再起動、サービスの停止、ジョブの失敗など)は今までどおり画面に出る
- 時間帯の根拠: 最初の更新は 12:00(gps001b・wap001b・backup001)。パッケージ数の項目は 1時間ごとに読み、値が変わらない間は 12時間に1回だけ保存するため、障害は最長で約12時間続く(2026-12-26 の実機: 16台で 12:17〜20:24 に発生、解決は 12/27 0:17〜2:43)。OS の説明の項目は、カーネルの更新後の再起動(翌日 0:29〜5:59。raspberrypi-desktop は月末日 21:59)のあとに変わり、値が変わらない間は1日に1回だけ保存するため、最長で翌々日の 7:00 ごろまで続く(2026-12-31 の実機: raspberrypi-desktop で 22:09〜1/1 2:09)
- 予定の日以外にパッケージ数や OS の説明が変わった場合(手作業の更新、raspberrypi-desktop の OS の自動更新など)は、今までどおり画面に出る
- 2種類とも深刻度は「軽度の障害」より低く、メールはもともと送られない
- 標準テンプレートは変更していない。定義は roles/zabbix_maintenance/defaults/main.yml(tags を指定)

### 3.4 proxyvm001b のメモリ・CPU の検知(2027-01-02 に登録。生成AIの設計)

目的: 作業端末の故障で、proxyvm001b を作業端末(Teraterm など)として使っているため、メモリ使用率が高くなることが多い。新しい作業端末が使えるようになるまでの間、proxyvm001b のリソース監視の検知を画面に出さない(利用者の 2027-01-02 の依頼。期間の目安は 1月末まで)。

| 項目 | 設定 |
|---|---|
| メンテナンス名 | resource-proxyvm001b-202701 |
| 対象 | proxyvm001b |
| データ収集 | あり |
| 抑止する障害 | タグ component: memory または component: cpu(値が一致)の付いた障害だけ |
| 期間 | 2027-01-02 0:00 〜 2027-02-01 0:00(1回だけ。30日) |

- 該当する障害(標準テンプレート Windows by Zabbix agent 8.0): High memory utilization(軽度の障害)、The Memory Pages/sec is too high、Number of free system page table entries is too low、High CPU utilization、CPU privileged time is too high、CPU interrupt time is too high(以上は警告)
- 期間中は、該当の障害は画面に出ず、メールも送られない(4章の「メンテナンス期間中は送信を待つ」)。期間が終わった時点で続いている障害は、そのとき画面に出て、軽度の障害以上はメールが送られる
- データの収集と、Global view のメモリ使用率・CPU 使用率の列の表示は続く。死活、サービスの停止、イベントログ、ディスクの障害は、今までどおり画面に出る
- 2026-12-26 0:00〜2027-01-02 0:30 に proxyvm001b で出た障害(実機の API)のうち該当するのは「The Memory Pages/sec is too high (over 1000 for 5m)」の3回(2026-12-31 23:50〜2027-01-01 0:49 の間、合計 27分。タグ component: memory)。CPU の障害は出ていない(リソース監視の抑止の依頼のため、対象に含めた)
- 2027-02-01 0:00 に自動で終わる。戻す作業は無い。期間を延ばすときは、roles/zabbix_maintenance/defaults/main.yml の active_till と duration を変える
- 標準テンプレートと障害の条件(90% など)は変更していない

## 4. 通知

- 2026-10-18 の決定「メール等の通知手段は使わず、ダッシュボードで確認する」を、2026-12-04 に利用者が変更した。軽度の障害以上をメールで送り、警告以下は今までどおりダッシュボード(Global view)で確認する
- 定義: zabbix_mail.yml(ロール zabbix_mail)。humidai002(localhost)から ansible.builtin.uri で Zabbix API を直接呼ぶ。内容が同じ場合は更新しない(changed=0)

| 項目 | 内容 |
|---|---|
| 送信元 | 利用者が普段使っている Google アカウント(2段階認証が有効。アプリパスワード「Zabbix」を発行)。送信専用のアカウントを作る予定だったが、作ったアカウントに Google の確認コードの SMS が届かずログインできなくなったため、2026-12-05 に切り替えた。アドレスとアプリパスワードはリポジトリに含めず、humidai002 の ~/.zabbix_mail_from、~/.zabbix_mail_password(権限 600)から読み込む |
| メディアタイプ | Mail-Gmail(新規。標準の「Email」「Gmail」は変更しない)。smtp.gmail.com、ポート 587、STARTTLS、ユーザー名とパスワードで認証、プレーンテキスト。SMTP の値は Zabbix 7.0 の初期データの「Gmail」と同じ |
| 送信の経路 | Zabbix server(raspberrypi-zabbix)から smtp.gmail.com へ直接接続する(Zabbix の Email にはプロキシの設定が無い)。2026-12-04 に TCP 587 へ接続できることを確認済みで、NVR510 のフィルタは変更していない |
| 送信先 | ユーザー Admin のメディア(アドレスは humidai002 の ~/.zabbix_mail_to。権限 600)。重要度は軽度の障害・重度の障害・致命的な障害、時間帯は毎日終日 |
| アクション | メール通知(軽度の障害以上)(新規。標準の「Report problems to Zabbix administrators」は無効のまま変更しない)。条件はトリガーの重要度が軽度の障害以上。障害の発生時に1回、解決時に1回送る(繰り返しは送らない) |
| メンテナンス期間中 | 送信を待つ(Pause operations for suppressed problems)。期間が終わった時点で続いている障害は、そのとき送られる。期間中に解決した障害が送られないことは、マニュアルの記載だけでは未確認(登録後の最初の定期再起動で確認する) |
| 件名・本文 | 件名は「[Zabbix] 障害: ホスト名 障害名」「[Zabbix] 解決: ホスト名 障害名」。本文は発生日時(解決日時・継続時間)、ホスト、障害、重要度、値、イベントID(roles/zabbix_mail/defaults/main.yml の zabbix_mail_message_templates) |

- アプリパスワードは Zabbix API から読み出して比べられないため、アプリパスワードだけを変えたときは `ansible-playbook zabbix_mail.yml -e zabbix_mail_update_password=true` で登録し直す
- Google アカウントのパスワードを変えると、アプリパスワードはすべて無効になる(Google のヘルプの記載)。その場合はアプリパスワードを作り直し、~/.zabbix_mail_password を書き換えて、上のコマンドで登録し直す
- 送信先を変えるときは ~/.zabbix_mail_to を書き換えて zabbix_mail.yml を実行する
- 送信元を別のアカウントに変えるときは、~/.zabbix_mail_from と ~/.zabbix_mail_password を書き換えて zabbix_mail.yml を実行する(送信元のアドレスが変わるので、アプリパスワードも一緒に登録し直される)
- メールの送信結果は、Zabbix の画面の「レポート」→「アクションログ」で確認できる

## 5. ダッシュボード

- 定義: zabbix_dashboard.yml(ロール zabbix_dashboard)
- community.zabbix 4.1.0 にダッシュボード用のモジュールが無いため、humidai002(localhost)から ansible.builtin.uri で Zabbix API(dashboard.get / dashboard.update)を直接呼ぶ
- 定義(roles/zabbix_dashboard/defaults/main.yml)に無いウィジェットの設定は変更しない。内容が同じ場合は更新しない(changed=0)
- 表で使うホストグループの ID は、実行のたびに hostgroup.get で取得する

### 5.1 Global view の変更内容(2026-12-04 に変更)

| ウィジェット | 内容 |
|---|---|
| サーバー・NW機器の状態(Top hosts) | 全22台(メンテナンス中のホストも表示)、ホスト名順。列はホスト名、死活(ICMP)、CPU 使用率、メモリ使用率、ディスク使用率(/)、ディスク使用率(/boot/firmware)(2026-12-20 に追加。値が出るのは NFS ブートの5台だけ。この5台は「ディスク使用率(/)」が空欄)、ディスク使用率(/nfs)・ディスク使用率(/samba)・ディスク使用率(/nfs2/backup)(2026-12-20 に追加。利用者の指示。値が出るのは nas001b だけ。3つとも標準テンプレートの項目で、以前から監視している)、ディスク使用率(C:)。左上に置く。高さに収まらない下の行は、ウィジェットの中でスクロールする(2026-12-04 利用者の指示) |
| 主要サーバーのプロセス(Top hosts。追加) | gps001b、ntp001〜ntp004、proxy001b、proxyvm001b、dns001b、dns002b、cache001b(ホストグループ Role/GPS、Role/NTP、Role/Proxy、Role/DNS、Role/Cache)。列はホスト名、chrony、gpsd、named、unbound、pihole-FTL(2026-12-19 に追加)、squid、squidsrv。動作中は緑、停止は赤。項目が無いホストの列は空欄 |
| System information、時計、ホスト稼働状況、重要度別の障害数、現在の障害 | 位置・大きさだけを変更(設定は初期データのまま) |
| 配置(2026-12-04 利用者の指定) | 上段: 左半分に「サーバー・NW機器の状態」、右半分に「主要サーバーのプロセス」とその下に時計。中段: 左半分にホスト稼働状況、右半分に重要度別の障害数。下段: 左から3分の2に現在の障害、その右横に System information |
| Performance、Performance のグラフ、Geomap | 削除(Performance は Zabbix server 自身の処理量。Geomap はホストに緯度・経度を登録していないため何も表示されない) |

- 「主要サーバーのプロセス」の Linux の列は、独自テンプレートの数値の項目「Service <ユニット名> running」(active なら 1、それ以外は 0。03_groups_templates.md の 3章)を表示する。Top hosts は数値の項目にしか色を付けられないため
- 列「NTP(UDP 123)」(項目「UDP port 123 listening」)は、2026-12-20 に利用者の指摘で表から削除した(生成AIが目的の説明なしに加えていた列)。監視は変えていない。UDP の 123番の待ち受けが無くなると、今までどおり「UDP port 123 is not listening」(軽度の障害)が「現在の障害」に出て、メールが送られる
- squidsrv の列は、Windows by Zabbix agent の項目「State of service "squidsrv" (Squid for Windows)」(0 = Running)を表示する
- ウィジェットは種類と名前で見分ける(widgetid は使わない)

- Global view の「ホスト稼働状況」は合計19台と表示される(初期設定ではエージェントのインターフェースだけを数えるため、ネットワーク機器3台は含まれない)

### 5.2 Rundeck ジョブの履歴(2026-12-19 に追加。生成AIの設計)

- 経緯: 利用者の希望は「ジョブの開始・正常終了を情報として画面に出す」。実行中だけ出る「Rundeck job running」(06_rundeck.md の 11章)は、数秒で終わるジョブでは画面で見えなかった
- ウィジェット「Rundeck ジョブの履歴」(種類は「障害」)を、Global view の一番下(Current problems と System information の下)に全幅で追加した。ほかのウィジェットの位置と大きさは変えていない
- 設定: 表示は「ヒストリ」(解決済みも含める)、障害名に「Rundeck job」を含むものだけ、10 行まで(それ以上はウィジェットの中でスクロール)
- 1行がジョブの1回の実行。発生した時刻がジョブの開始、解決した時刻がジョブの終了。「Rundeck job running: グループ/ジョブ名」(情報)と「Rundeck job failed: グループ/ジョブ名」(軽度の障害)の両方が出る
- 定義は roles/zabbix_dashboard/defaults/main.yml の zabbix_dashboard_extra_widgets。種類と名前で見分け、無ければ追加する
- 2026-12-19 に、表(Top hosts)の定義を Zabbix 8.0 の形式に変更した(初期値と同じ項目を書かない)。画面の表示は変わらない

## 6. 障害として扱わないもの

| 対象 | 内容 | 対応 |
|---|---|---|
| proxyvm001b の自動起動サービス4件 | GoogleUpdater 2件、LMS、BtLockerService(停止が正常) | ホストマクロ {$SERVICE.NAME.NOT_MATCHES} で自動検出から除外 |
| gps001b の定期運用の時間帯 | OS 再起動・gpsd 停止 | メンテナンス期間 gps001b-reboot で抑制 |
| 各サーバーの定期再起動の時間帯 | has been restarted、Service … is not active、UDP port 123 is not listening、wap001b の Interface usb0: Link down | メンテナンス期間(3.2 の 10件)で抑制 |

## 7. 現在の状態(2026-11-02 時点)

- 全22台を登録。SNMP 3台は取得可能、ICMP は全台取得可能

### 7.1 取得不可のアイテム(13件、対応しない)

| ホスト | 件数 | アイテム | 原因(エラーメッセージで確認) |
|---|---|---|---|
| Zabbix server | 10 | connector manager・connector worker・ipmi manager・ipmi poller・java poller・report manager・report writer・snmp trapper・vmware collector の稼働率、vmware buffer | 該当するプロセスが起動していない(No "…" processes started) |
| Zabbix server | 1 | zabbix[connector_queue] | connector が起動していない(StartConnectors 未設定) |
| backup001 | 1 | /sys/class/net/usb0/speed | カーネルが速度を返さない(invalid argument) |
| wap001b | 1 | /sys/class/net/wlan0/speed | カーネルが速度を返さない(invalid argument) |

### 7.2 Log message detected の対応

| 日付 | 内容 | 定義 |
|---|---|---|
| 2026-10-31 | トリガーの式を count(…,10m)>0 から nodata(…,10m)=0 に変更。2章のとおり、10分間新しい行が無ければ障害は自動で解決する(変更前は新しい行が来ない間は再計算されず、障害のまま残っていた) | roles/zabbix_templates/templates/custom_template.yml.j2 |
| 2026-11-01 | logrotate の失敗(17台):初期構築時の退避ファイル /etc/logrotate.d/rsyslog.org と /etc/logrotate.d/rsyslog の定義が重複していたため、rsyslog.org を /etc/logrotate.d.org/ へ移動 | logrotate_fix.yml |
| 2026-11-02 | logrotate の失敗(raspberrypi-desktop):/etc/logrotate.d/rsyslog・rsyslog-custom の su syslog adm(グループ adm では /var/log に書き込めない)の行を削除。rsyslog は OS 標準の内容に戻った | logrotate_error_fix.yml |
| 2026-11-02 | logrotate 実行時の squid の ERROR の行(proxy001b):/etc/squid/squid.conf の logformat combined(組み込みの書式の再定義で、squid は無視していた)の行を削除 | logrotate_error_fix.yml |
| 2026-11-02 | squid の DNS エラー(proxy001b):pwm-image.trendmicro.com・pwm-cdn.trendmicro.com は宛先側の DNS に A レコードが無く(CloudFront への CNAME のみ)、squid が DNS failure の ERROR を出していたため、/etc/squid/squid.conf の「http_access allow lan」の直前に、2 つのホスト名への要求を DNS で調べる前に拒否する「acl dns_nodata_dst dstdomain …」と「http_access deny dns_nodata_dst」を追加 | proxy001b の /etc/squid/squid.conf(手作業で変更。別チャット「squid DNS エラー対応」) |
| 2026-11-27 | 調べた結果、対応が不要と判断した行をログ監視から外した(2.1)。Linux は 29 件、Windows は 1 件の条件。2026-11-03〜11-24 に収集した 41,867 行のうち 5,928 行が対象 | roles/zabbix_templates/defaults/main.yml(zabbix_log_exclude、zabbix_eventlog_exclude) |
| 2026-11-27 | stork-server の Kea Leases puller のエラー(dhcp001b。約1分ごとに出続け、/var/log/syslog の障害が 10/18 から解決しなかった):Stork サーバーが全リースの取得(リーストラッキング)をエージェントに要求し、エージェントでその機能を有効にしていないため「This feature is not enabled.」で失敗していた。使っていない機能のため、Stork の画面「Configuration > Settings」の「Kea Leases Puller Interval」を 60 から 0 にして取得を止めた(戻すときは 60)。09:54:55 の行を最後に止まり、障害も解決 | dhcp001b の Stork の設定(画面で変更) |
| 2026-11-27 | squid の DNS エラー(proxy001b):pwm-image.trendmicro.jp は宛先側の DNS に A レコードが無く(CloudFront への CNAME のみ)、ipv6.msftconnecttest.com は IPv6 のアドレス(AAAA)しか無い(proxy001b は IPv6 無効)ため、squid が DNS failure の ERROR を出していた。2026-11-02 に追加した /etc/squid/squid.conf の「acl dns_nodata_dst dstdomain …」の行に、この 2 つのホスト名を追加(DNS で調べる前に拒否し、403 を返す)。コピーは /etc/squid/squid.conf.bk20261127 | proxy001b の /etc/squid/squid.conf(手作業で変更) |
| 2026-11-27 | PoE HAT のファン制御の行(起動時の raspberrypi-poe-pwm、ntp003 の power_supply rpi-poe):config.txt の dtoverlay=rpi-poe・rpi-poe-plus は Raspberry Pi 公式の PoE HAT 用の設定で、Waveshare 製の HAT には効かない。Raspberry Pi 5(proxy001b、wap001b)はファームウェアが問い合わせを受け付けず -EINVAL・-22 になるため、この行だけをログ監視から外した。ntp003(Raspberry Pi 4 Model B、Waveshare 製)は HAT が応答せず -EIO・-5 が出続けていたため、/boot/firmware/config.txt の dtoverlay=rpi-poe-plus と dtparam=poe_fan_temp0〜3 の 5 行をコメントにした(コピーは /boot/firmware/config.txt.bk20261127。反映は次の OS 再起動)。公式の PoE HAT を載せたホスト(dns002b、web001b、web002b、dhcp001b、gps001b、ntp004)の -EIO・-5 は、HAT が応答しないことを示すため外していない | roles/zabbix_templates/defaults/main.yml(zabbix_log_exclude)、ntp003 の /boot/firmware/config.txt(手作業で変更) |
| 2026-11-27 | named の query failed(dns001b・dns002b。2026-11-03〜11-24 に 1,443 行):REFUSED(116 行)は、allow-query の許可範囲(192.168.100.0/24、192.168.200.0/24、127.0.0.1)の外の 169.254.x.x からの問い合わせを設定どおり拒否した記録のため、ログ監視から外した。timed out・SERVFAIL・failure(1,327 行)は、上位の cache001b(unbound。named は forwarders 192.168.100.16、forward only)が応答しなかった、または失敗を返した記録で、名前解決の失敗を検知できる唯一の行のため外していない。調査結果:(1) 集中した 3 つの時間帯(11/06 10:20〜10:39、11/10 19:10〜19:19、11/17 03:40〜03:59)に、NVR510 のログに回線・トンネルの切断や再接続の記録は無い。(2) cache001b から転送先の DNS(プロバイダの 2 つ、8.8.8.8、1.1.1.1)への問い合わせは途切れておらず、失敗が集中した分には通常の 10〜80 倍に増えていた。(3) unbound の統計では、処理待ちのあふれ(requestlist exceeded)は 11/01〜11/15 の期間も 11/15 以降も 0 で、cache001b が処理しきれなかったのではない。(4) 11/15 の起動以降、unbound は discard-timeout(既定 1900 ミリ秒)で 4,857 件の問い合わせを応答せずに破棄している。転送先からの応答に 1.9 秒を超えてかかった問い合わせで、named 側では timed out になる。(5) SERVFAIL・failure の理由は、unbound の今の設定(log-servfail が無効、記録先は /var/log/unbound/unbound.log)では記録されておらず、特定できていない | roles/zabbix_templates/defaults/main.yml(zabbix_log_exclude) |
| 2026-11-27 | cache001b の unbound の記録の追加(named の SERVFAIL・failure の理由を次に起きたときに特定するため):/etc/unbound/unbound.conf.d/log-servfail.conf を追加し、log-servfail: yes にした。動作中の unbound には unbound-control set_option log-servfail: yes で反映(再起動・設定の読み直しはしていない)。理由の行は /var/log/unbound/unbound.log に記録され(use-syslog: no)、syslog には出ないため Zabbix の検知は増えない。あわせて、定義が無かった unbound.log のローテーションを /etc/logrotate.d/unbound に追加(su unbound unbound、monthly、rotate 12、compress、delaycompress、create 0664 unbound unbound、postrotate で unbound-control log_reopen)。unbound-checkconf と logrotate -d でエラーが無いことを確認 | cache001b の /etc/unbound/unbound.conf.d/log-servfail.conf、/etc/logrotate.d/unbound(Ansible の copy で配置) |
| 2026-11-28 | snmpd の起動失敗(Zabbix server = raspberrypi-zabbix。OS の起動のたびに Error opening specified endpoint "[::1]" で終了):snmpd は 2026-09-26 に zabbix-server-pgsql の「推奨」パッケージとして自動で入り、初期設定(/etc/snmp/snmpd.conf の agentaddress 127.0.0.1,[::1])のまま IPv6 のアドレスでも待ち受けようとする。raspberrypi-zabbix は IPv6 を Kernel レベルで無効にしている(/proc/cmdline に ipv6.disable=1)ため起動できず、導入時(9/26)と記録が残る OS 起動(10/25、11/1、11/15)のすべてで失敗していた(正常に起動した記録は無い。導入時の失敗は構築時に確認されていなかった)。Zabbix に登録された SNMP の問い合わせ先は NVR510・NVR500・WLX212 の 3 件だけで、raspberrypi-zabbix 自身あての登録は無い。NW 機器への SNMP の問い合わせは必須のライブラリ(libsnmp40t64)が行い、snmpd は使わない。snmpd の自動起動を無効にした(systemctl disable snmpd。パッケージと設定ファイルは残す。戻すときは systemctl enable snmpd。このホスト自身を SNMP で監視する場合は、戻したうえで待ち受けアドレスの設定を直す) | raspberrypi-zabbix の snmpd.service の自動起動(手作業で変更) |
| 2026-11-28 | NW 機器(NVR510・NVR500・WLX212)のインターフェースの監視が動いていないことを確認(対応はこれから):3 台にあるのは死活(ICMP)とシステム情報、NVR510・NVR500 の CPU・メモリ使用率だけで、インターフェースごとの項目(通信量・エラー・リンクの状態。キーが net.if で始まるもの)は 0 件。標準テンプレート Network Generic Device by SNMP の「Network interfaces discovery」が、NVR500 と WLX212 では「Cannot accurately apply filter: no value received for macro "{#IFALIAS}"」(機器が ifAlias を返さず、テンプレートの絞り込みを評価できない)、NVR510 では「Timeout while retrieving data from "192.168.200.1:161"」(取得不可)になっている。いつからこの状態かは未確認で、これまで確認されていなかった。あわせて、NW 機器の監視内容(SNMPv2c・読み出し専用・トラップなし、監視する項目)は当時の生成 AI が決めたもので、利用者に確認されていない | (未対応) |
| 2026-11-28 | NW 機器のインターフェースの監視を追加:独自テンプレート Net-Yamaha-IF を作り、NVR510・NVR500・WLX212 にリンクした。名前(ifDescr)の一覧を項目 yamaha.net.if.walk で1時間ごとに取得し(この項目だけ待ち時間 60 秒)、名前がマクロ {$YAMAHA.IF.NAME.MATCHES}(値 `^(LAN1\|LAN2\|eth0\|wifi0\|wifi1)$`)に一致するインターフェースに、1分間隔の項目(受信量・送信量、エラー数、破棄数、速度、リンクの状態)を作る。リンクが上がっていた状態から下がったときに障害(警告)にする(下がったままの NVR500 の LAN2 は障害にならない)。標準テンプレート Network Generic Device by SNMP は変更していない。監視対象(NVR510・NVR500 の LAN1・LAN2、WLX212 の eth0・wifi0・wifi1)、リンクダウンを障害にする範囲、SNMP トラップを受けないことは、生成AIの設計で、利用者が承認した事項ではない(2026-12-13 訂正。利用者の指摘) | roles/zabbix_templates/defaults/main.yml(Net-Yamaha-IF)、roles/zabbix_templates/templates/custom_template.yml.j2、roles/zabbix_hosts/defaults/main.yml(コミット afaa85b) |
| 2026-11-29 | NVR510 配下のスイッチのポートをインターフェースの監視の対象から外した:2026-11-28 23:44 ごろに、リンクが上がっているポート 57 個(456 項目、1分間隔)を対象に加えたところ、NVR510 が通信を処理しきれなくなった。実機の記録:NVR510 の SNMP の取得が 11/28 23:44:35〜11/29 0:19:33 の間だけ数分おきになった。NVR510 のログに、配下のスイッチ・無線 AP(11台)が管理から外れた記録([SWCTL] detect down)が 11/28 23:4x〜11/29 0:1x に 154 行(10月〜12月のログで、ほかは 10/20 の 1 行だけ)。NVR510(VLAN200。PLC を通らない)と NVR500 の両方が、0:02 と 0:09〜0:11 に ping に応答しなかった(Zabbix は NVR500 の Unavailable by ICMP ping を 0:11:50〜0:12:51 に検知。NVR500 は停止・再起動していない)。0:17 ごろに 456 項目を Zabbix API で無効にし、定義から外した。スイッチのポートは監視しない(加える場合は、先に NVR510 が応答できる項目数・間隔を測定する)。2026-12-01 22:31 に、変更後の定義で一覧の取得・自動検出が正常で、LAN1・LAN2 の値が更新されていることを確認。無効にした 456 項目は Zabbix に残っている(うち 284 件は無効にする前の「取得不可」の表示のまま。問い合わせは行われない) | roles/zabbix_templates/defaults/main.yml、roles/zabbix_templates/templates/custom_template.yml.j2(コミット 7908589) |
| 2026-11-29 | backup001 の rpi-usb-gadget-ics.service の異常終了(Failed with result 'signal')の行をログ監視から外した:Raspberry Pi 公式パッケージ rpi-usb-gadget の常駐プログラム ics-watch が SEGV で終了し、systemd が3秒後に再開する記録。backup001 は USB ガジェットを固定アドレスで使うため、このプログラムが行う接続の切り替えは起きない。起動の失敗(exit-code など)の行は外していない | roles/zabbix_templates/defaults/main.yml(zabbix_log_exclude。コミット c79d31f) |
| 2026-11-29 | wayvnc の起動失敗の行(5 条件)をログ監視から外した:2026-11-28 の定期パッケージ更新で wayvnc パッケージが更新され、更新処理が、無効(disabled)のままの wayvnc.service を起動した。OS 標準の /etc/wayvnc/config は address=::(IPv6)で、IPv6 を Kernel レベルで無効にしているため待ち受けに失敗し、次の OS 再起動まで起動と失敗を繰り返した(raspberrypi-zabbix・dns001b・ntp001 で毎分)。wayvnc を入れているのは raspberrypi-zabbix・dns001b・ntp001・gps001b の4台で、4台とも VNC は使っていない。OS 標準の設定は変更していない | roles/zabbix_templates/defaults/main.yml(zabbix_log_exclude。コミット 46ad8b2) |
| 2026-11-29 | backup001 の起動時の /nfs のマウント失敗(nfs.mount: Failed)を直した:usb0(USB ガジェット)の接続は、NetworkManager の起動処理ではなく rpi-usb-gadget の ics-watch があとから有効にするため、network-online.target が usb0 を待たず、systemd が /etc/fstab の /nfs をマウントする時点でネットワークが届いていなかった。NFS サーバー(192.168.200.7)へ ping が届くまで待つ /home/script/usb0_wait_online.sh と usb0-wait-online.service を、network-online.target の前に追加した。/etc/fstab、/etc/rc.local、/home/script/chk_mnt.sh、rpi-usb-gadget の設定は変更していない。2026-11-30 23:29 の定期再起動で、「usb0_wait_online: 192.168.200.7 is reachable (tries: 8)」と記録され、マウントの失敗の行が出ないことを確認 | backup001_usb0_wait_online.yml(コミット 86f079c) |
| 2026-12-01 | ログ監視の収集条件に、利用者のスクリプトが logger で記録する失敗のメッセージを足した:「に失敗しました」(chk_mnt.sh などのマウント・アンマウントの失敗)、「NTP同期失敗」(hwclock_sync_rtc0.sh)、「seems to be down」「is still down」(lan.sh)。英語の6語では、これらの日本語・英語の行を収集できていなかった(監視設定の考慮漏れ)。ntp001 で試験の行を記録し、日本語の行が収集されることを確認 | roles/zabbix_templates/defaults/main.yml(zabbix_log_include)、roles/zabbix_templates/tasks/main.yml(コミット 9f8ae60) |
| 2026-12-01 | named の query failed(dns001b・dns002b の timed out・SERVFAIL・failure)の原因と対応:端末からの問い合わせが急に増えたとき、cache001b の unbound から同じ転送先への通信が、NVR510 の MAP-E(tunnel 1、NAT ディスクリプター 20000)で使えるポート 240 個を超えていた(同じ転送先に数秒で 780〜2,165 件)。cache001b に /etc/unbound/unbound.conf.d/zz-outgoing-port.conf(outgoing-port-avoid: 0-65535、outgoing-port-permit: 61000-61127、outgoing-range: 25)を追加し、10:13 に reload した。既存のファイルと NVR510 は変更していない。この設定はマニュアルとソースの読み取りで決めたもので、事前の動作検証はしていない。変更後は、2026-12-01 22:35 の時点で /var/log/unbound/unbound.log に SERVFAIL の行が無く(最後の行は 10:12)、Zabbix も query failed を収集していない。経過を見る | cache001b の /etc/unbound/unbound.conf.d/zz-outgoing-port.conf(手作業で追加。戻すときは、このファイルを削除して unbound-control reload) |
| 2026-12-01 | nas001b の「NTP同期失敗」(nas001b の定期再起動の直後。11/15、11/29):/home/script/hwclock_sync_rtc0.sh の同期先が、nas001b に依存する NFS ブートの ntp003・ntp002 だけだったため、nas001b の起動直後は同期できなかった。同期先の先頭に ntp001(192.168.200.9)を足した(9行目を targets=("192.168.200.9" "192.168.200.13" "192.168.200.12") に変更) | nas001b の /home/script/hwclock_sync_rtc0.sh(手作業で変更。コピーは hwclock_sync_rtc0.sh.bk20261201) |
| 2026-12-01 | wap001b の「eth1 seems to be down」(nas001b の定期再起動の時刻。11/1、11/15、11/29、12/1):/home/script/lan.sh の ping の送り先が nas001b(192.168.200.7)で、nas001b の再起動と重なると、インターフェースが止まったと判定していた(実際のインターフェースの停止は無かった)。送り先を 192.168.200.1 に、対象のインターフェースを eth2 に変更した(3行目 IP_FOR_TEST="192.168.200.1"、8行目 INTERFACE="eth2") | wap001b の /home/script/lan.sh(手作業で変更。変更前の内容の写しは lan.sh.bk20261201) |
| 2026-12-01 | logbackup001 の「augenrules[番号]: failure 1」の行をログ監視から外した:監査の規則を読み込むときに表示される設定値(auditctl -f。0=silent 1=printk 2=panic、既定は 1)で、失敗の記録ではない。規則の読み込みの失敗の行は外していない | roles/zabbix_templates/defaults/main.yml(zabbix_log_exclude。コミット 54cece4) |
| 2026-12-01 | wap001b の「kernel: usb 3-1: clear tt 番号 (8000) error -32」の行をログ監視から外した:backup001 が USB で接続し直したとき(backup001 の OS の起動・再起動など)に、wap001b の USB ハブが出す記録。backup001 の接続が切れたことは、wap001b の usb0 の Link down と backup001 の死活監視で検知する | roles/zabbix_templates/defaults/main.yml(zabbix_log_exclude。コミット 54cece4) |
| 2026-12-01 | raspberrypi-desktop の「apt.systemd.daily[番号]: tar: Exiting with failure status due to previous errors」(2026-11-29 6:36)の行をログ監視から外した:Ubuntu の OS 標準の自動更新(unattended-upgrade)は、パッケージを導入する前の設定ファイルの確認で、新しいパッケージの conffiles の各行をファイル名として tar に渡す。binutils の更新(2.46-3ubuntu2 → 2.46-3ubuntu2.1)の conffiles に「remove-on-upgrade /etc/gprofng.rc」(更新時にその設定ファイルを削除する指定)の行があり、行全体をファイル名として渡したため、tar が「Not found in archive」とこの行を出した。パッケージの更新は正常に終わっている。unattended-upgrades の不具合で、開発元は 2026-11-12 のコミット e8cc4e7 で修正済み(2.14 までのリリースには入っていない。Ubuntu 26.04 向けの修正版の時期は未確認)。OS のパッケージのファイル(/usr/bin/unattended-upgrade)と apt の設定は変更していない。ログ監視から外すのは根本の修正ではない | roles/zabbix_templates/defaults/main.yml(zabbix_log_exclude。コミット bab2d47) |
| 2026-12-01 | raspberrypi-desktop の「rundeckd.service: Failed with result 'exit-code'」を直した:Rundeck(Java)は、停止の合図(SIGTERM)を受けると終了コード 143 で終了する。rundeckd.service は、Rundeck のパッケージの /etc/init.d/rundeckd から systemd が自動で作る定義(/run/systemd/generator.late/rundeckd.service)で、正常終了として扱う終了コードは 0 と 5・6 だけのため、通常の停止のたびに失敗と記録していた(2026-11-10〜11-30 の停止 6 回が、すべて終了コード 143。Zabbix が収集したのは、OS の再起動を伴わない 4 回)。追加の設定ファイル /etc/systemd/system/rundeckd.service.d/success-exit-status.conf(SuccessExitStatus=143)を置いた。/etc/init.d/rundeckd と自動で作られる定義は変更していない。143 以外の終了コードは、これまでどおり失敗と記録される。22:23:59 の再起動の試験で、停止の記録が「Deactivated successfully」になり、Zabbix の検知が出ないことを確認 | rundeck_service_exit_status.yml(コミット 2a97563) |
| 2026-12-01 | cache001b の unbound.log の 12月のローテーションを確認:2026-12-01 0:16:20 に切り替わり、切り替え前から動いていた unbound が、新しいファイルに書き込みを続けている(postrotate の unbound-control log_reopen が働いている)。所有者・権限は定義どおり(unbound:unbound、664) | cache001b の /etc/logrotate.d/unbound(変更なし) |
| 2026-12-12 | ntp001 の「wireplumber[番号]: wp-event-dispatcher: … failed: failed to activate item: Object activation aborted: proxy destroyed」(2026-12-06 0:57:01)の行をログ監視から外した:Rundeck のジョブ flag-reboot-sun-0058 の SSH ログインで pi 用のサービス一式が起動し、ジョブが1秒で終わってログアウトしたため、起動途中の wireplumber が出した行。根本解決ではない(表示そのものは残る)。OS 標準のサービスの設定は変更していない。対象は全 Linux ホスト(生成AIの設計) | roles/zabbix_templates/defaults/main.yml(zabbix_log_exclude。41件) |
| 2026-12-13 | dhcp001b の stork-agent の「You have two sets of certificates on the disk …」(警告。2026-12-12 15:04 と 12-13 3:59 の起動時)を直した:Stork 2.5.1 で、agent の証明書とトークンの保存場所が /var/lib/stork-agent/certs・tokens から /var/lib/stork-agent の直下に変わり、古い場所に 2026年4月のファイルが残っていた。2026-12-12 の更新で入った 2.6.1 から、両方にあると起動のたびにこの警告を出す(文中の fails が収集条件に当たる)。agent が新しい場所を使っていることと、stork-server との接続に失敗の記録が無いことを確かめ、開発元(ISC)の案内に沿って古い場所を無くした(削除はせず、certs.bk20261213・tokens.bk20261213 に名前を変えた)。10:33 に stork-agent だけを再起動し、警告が出ないことを確認した。ログ監視の条件は変更していない | dhcp001b の /var/lib/stork-agent(手作業。戻すときは、名前を certs・tokens に戻す) |
| 2026-12-13 | dns001b の named の query failed (timed out) 1行(2026-12-13 2:59:43。Zabbix の収集は 3:00:21):cache001b の定期再起動で unbound が止まっていた 2:59:20〜2:59:40 に、端末(192.168.100.48)から問い合わせが来た。named は cache001b だけに転送する(forward only)ため、解決できなかった。11月の query failed(通信の集中。12/1 に対応)とは別の原因。メンテナンス期間 reboot-sun-1st-0257 の対象に dns001b・dns002b を加えた(3.2。抑止であり、根本解決ではない)。ログ監視の条件は変更していない | roles/zabbix_maintenance/defaults/main.yml |
| 2026-12-26 | ログ監視の項目に maxdelay(600 秒)を追加(2章)。きっかけ:2026-12-20 のブレーカーダウンとルーターの再設定で外部へ通信できなかった間に、named の query failed が dns001b で 1,433,548 行、dns002b で約 85万行記録され、エージェントが送る行数の上限のため、Zabbix の収集が 12/25 19:38 まで続いた。その間、2台の「Log message detected in /var/log/syslog」は出たままで、新しい行の検知も遅れていた。Zabbix の履歴の時刻は収集した時刻で、行が記録された時刻ではない | roles/zabbix_templates/defaults/main.yml(zabbix_log_maxdelay)、roles/zabbix_templates/templates/custom_template.yml.j2 |
| 2026-12-26 | wap001b の nm-dispatcher の「Error: ipv4: Address already assigned.」と 99-usb0-static-ip の失敗(終了コード 2。12/26 12:02):パッケージ更新で network-manager が更新されて NetworkManager が再起動し、usb0 の up の処理がもう一度動いて、`ip addr add 192.168.250.2/30 dev usb0` が設定済みのアドレスに対して失敗した(過去のログにも同じ行がある)。スクリプトの `ip addr add` を `ip addr replace` に変えた。設定済みの状態で実行して終了コード 0 を確認 | wap001b の /etc/NetworkManager/dispatcher.d/99-usb0-static-ip(手作業。変更前は /etc/NetworkManager/99-usb0-static-ip.bk20261226) |
| 2026-12-26 | nas001b の「xhci-hcd xhci-hcd.0: WARN Set TR Deq Ptr cmd failed due to incorrect slot or ep state.」(12/21 08:16〜12/26 20:19 に9回):eth1(USB 接続の NIC、r8152。Bus 003 のポート1)の USB リセット。警告の直後に毎回「r8152-cfgselector 3-1: reset SuperSpeed USB device number 2 using xhci-hcd」が記録されている。2026-09 から経過を見ている事象で、12/20 の電源断のあとから、この警告の行を伴って出ている。リセットの時刻に、nas001b のリンクダウン・応答なしの検知は無い | 設定変更なし。機器の実際の事象のため、ログ監視から外さない |
| 2026-12-26 | 設定変更なしとした行(2026-12-13 08:45〜12-26 の確認):named の query failed のうち、1〜数ドメインだけの一時的な失敗(12/13 19:01 の tag.smdb.jp、12/15 03:30〜03:36 の 23行、12/18・12/19・12/22・12/24〜12/26 の各 2〜5行。12/15 は NVR510 のログに通信の記録以外の行が無く、4分で回復)、proxy001b の squid の a6.pinterest.com の DNS failure(12/13 19:07〜19:12 に3行)、wap001b の内蔵 Wi-Fi の brcmf の応答待ちの失敗(12/15 09:49 に2行)、proxyvm001b の ExPing.exe の異常終了(12/20 13:22。7.3 の 2026-12-09 の行と同じ)。2026-12-20 14:20〜18:30 ごろのブレーカーダウンと、ルーターの初期化・再設定の時間帯の行は、利用者の指定で対象外 | 変更なし |
| 2027-01-01 | named の query failed(dns001b 3,671 行・dns002b 2,705 行。1:11〜1:14、9:13〜9:25、10:11〜10:25):cache001b の unbound の転送先4つ(210.147.235.3、133.205.66.51、8.8.8.8、1.1.1.1)からの応答が、同じ時刻にそろって戻らなかった(unbound.log の SERVFAIL 942 行のうち upstream server timeout 324 行)。そのあと unbound が4つすべてを「停止中」と記憶し、問い合わせを外へ送らずに失敗を返した(no server to query 592 行。9:16〜9:18 は、Pi-hole が 352〜415 件/分を受けていた間、NVR510 を通った cache001b の通信が 4〜7 件/分)。始まりの時刻の cache001b の通信は 102〜167 件/分で、2026-12-01 の形(同じ転送先に数秒で 780〜2,165 件)ではない。送信元ポートは 61000〜61127 のままで、unbound の処理能力の不足も無い(requestlist.max=9、overwritten=0、exceeded=0)。問い合わせは NVR510 のフィルターを通って tunnel 1 へ出ており、応答が戻らなかった場所は NVR510 の IP マスカレードから先(tunnel 1、外部)までしか特定できていない(NVR510 に tunnel 1 の切断・再接続の記録は無い)。対応:unbound に infra-keep-probing: yes を追加した(既定の no では、停止中と記憶した転送先への再確認が最長 infra-host-ttl の 900 秒行われない)。応答が戻らなかったこと自体への設定変更は無い | cache001b の /etc/unbound/unbound.conf.d/zz-keep-probing.conf(pihole.yml で配置。07_pihole.md の 2章) |
| 2027-01-01 | dns001b の query failed 8行(3:05:14。問い合わせ元は cache001b 自身、名前は github.com・raw.githubusercontent.com):Pi-hole 本体更新のジョブ(毎月1日 3:05)が pihole-FTL を再起動した間(3:05:11 停止、3:05:14 起動)の失敗。メンテナンス期間 reboot-sun-1st-0257 の中(07_pihole.md の 8章) | 設定変更なし |
| 2027-01-01 | dhcp001b の stork-agent の「Failed to forward commands to Kea」(0:31:32 の1行。過去5週間でこの1行だけ):nas001b の定期再起動(0:29:20 停止、0:31:05 起動)の間、"/" を nas001b から受けている dhcp001b で Kea(kea-ctrl-agent、127.0.0.1:8000)の応答が止まり、要求が打ち切られた(context canceled)。dhcp001b は再起動しておらず、0:33:56 には Kea が正常に応答している。メンテナンス期間 reboot-sun-1st-0027 の中 | 設定変更なし(nas001b の再起動以外の時刻の同じ行を検知するため、ログ監視から外さない) |
| 2027-01-01 | dhcp001b の「hwclock: ioctl(RTC_RD_NAME) to /dev/rtc0 to read the time failed」「hwclock_sync: NTP同期失敗」(9:10:33。NFS の停止からの復旧後の起動):/home/script/hwclock_sync_rtc0.sh の同期先が NFS ブートの ntp003・ntp002 だけで、2台とも起動し直している最中だったため同期できなかった(proxy001b も同じ同期先だった)。時計は rc.local の ntpdig と systemd-timesyncd で合っている。RTC(rtc-ds1307)はこの起動でだけ読めず(前の3回の起動では読めている)、10:55 には読めて時刻も一致。読めなかった理由は記録に無い。対応:dhcp001b・proxy001b・nas001b の同期先を ("192.168.200.9" "192.168.200.13" "192.168.200.12" "192.168.200.14") にそろえた(192.168.200.14 は利用者の指定。13:29 に変更。3台とも ntp001・ntp004 への ntpdig は成功)。ほかのホストの同期先は gps001b・NVR510 などで、NFS ブートのホストに依存していない | dhcp001b・proxy001b・nas001b の /home/script/hwclock_sync_rtc0.sh の9行目(手作業。変更前のコピーは hwclock_sync_rtc0.sh.bk20270101) |
| 2027-01-01 | ntp001 の「lightdm[番号]: Could not chown user data directory /var/lib/lightdm-data/lightdm: Error setting permissions: No such file or directory」(0:59:44 の1行。定期再起動のあと。過去4週間には無い):lightdm の起動時の、不要な利用者のディレクトリの削除(非同期)と、利用者のディレクトリの所有者・権限の設定が重なった(src/shared-data-manager.c)。lightdm は enabled・active で影響は無い | ログ監視から外した(roles/zabbix_templates/defaults/main.yml の zabbix_log_exclude) |
| 2027-01-01 | raspberrypi-desktop の「ModemManager[番号]: <wrn> [plugin-manager] task 3,enx6c6e070e4048: failed: Operation was cancelled」(8:29:43 と 8:29:46 の2行):USB 接続の NIC(7.3)が 8:29:40・8:29:43・8:29:46 の3回、USB から切断されて再認識された。再認識のたびに ModemManager が機器の確認を始め、次の切断で打ち切られた行。8:29:50 にリンクが戻っている | 設定変更なし(機器の実際の事象のため、ログ監視から外さない。7.3 と同じ扱い) |

- 確認済み(2026-11-29):ntp003 は 11/29 0:31 の再起動のあと rpi-poe・raspberrypi-poe-pwm の行が出ていない。raspberrypi-zabbix は 11/29 2:00 の再起動のあと snmpd の起動失敗の行が出ていない
- 確認済み(2026-12-13):nas001b の 12/13 0:29 の定期再起動のあと、nas001b の「NTP同期失敗」と wap001b の「seems to be down」は出ていない
- 確認済み(2026-12-13):backup001 の 12/12 23:29 の定期再起動のあと、wap001b の clear tt の行は収集されていない
- 確認待ち:logbackup001 の次の再起動(2026-12-31 23:59)のあと、augenrules の行が収集されないこと
- 経過を見る:named の query failed(cache001b の unbound の送信元ポートの変更のあと。12/1 10:13〜12/13 08:45 は、cache001b の再起動中の1行だけ)、raspberrypi-desktop の USB 接続の NIC の切断の回数(7.3。12/1 22:28〜12/13 08:45 は 0回)
- 確認済み(2027-01-01 14:13〜14:18):named の query failed は、cache001b の unbound に infra-keep-probing: yes を追加したあと(13:36〜14:18)0 件(unbound.log の SERVFAIL も 0 件。設定値は yes)。効き目(外部が応答しない時間のあとの復旧が早まること)は、同じ事象が起きたときにだけ表れる。起きれば query failed はログ監視に出る
- 確認済み(2027-01-01 14:13):hwclock_sync_rtc0.sh の同期先の変更は、次の起動を待たずに、dhcp001b・proxy001b・nas001b で hwclock_sync.service を1回動かして確かめた。3台とも「NTP同期成功」(処理は約 11 秒かかる)
- 確認済み(2027-01-01):raspberrypi-desktop の USB 接続の NIC の切断の回数(7.3)は、11/30 3回、12/1 11回、12/18・12/21・12/25 各1回、12/29 8回、12/31 1回、1/1 3回(12/2〜12/17 は 0回)。使用中は内蔵の enp0s25 で、そのリンク断は 0回。設定と監視は変更なし。現物の対応は、利用者が行うときに行う(生成AIからは求めない)
- 確認済み(2026-12-13):定期再起動の時間帯のメンテナンス期間(3.2)は、12/12 23:29 と 12/13 の定期再起動で効いていた(3.2 の「2026-12-13 の確認」)。時間帯が終わった時点でまだ続いている障害は、抑止の記録が削除されて、通常の表示に戻る(Zabbix 7.0 のソース src/zabbix_server/timer/timer.c で確認)
- 未対応:NW 機器のインターフェースの監視のダッシュボード(Global view)への表示
- 未対応(ログ監視とは別に対応する):Waveshare 製の PoE HAT のファン制御が働いていない。config.txt の公式 PoE HAT 用の設定(温度のしきい値)は Waveshare 製の HAT のファンを制御しない(proxy001b・ntp003 で確認。wap001b の config.txt にも dtoverlay=rpi-poe-plus があり、同じ -EINVAL・-22 が出ている)。ファンの現在の動作と、HAT の型番ごとの制御方法は未確認

### 7.3 ログ以外の検知の調査結果

| 日時 | 検知 | 原因 | 対応 |
|---|---|---|---|
| 2026-11-21〜11-22 | backup001 の ICMP 応答なし | wap001b の記録では、11/21 11:40:20 に backup001 の USB が切断され、11/22 10:36:35 に再認識された。電圧不足の直後の USB の切断(backup001 は Raspberry Pi 3A+ で、wap001b につないだ USB ハブから、通信と電源を1本の USB ケーブルで受けている) | 利用者が OS の再起動で復旧させ、2026-11-28 に USB ケーブルを交換した。交換後は電圧不足の記録が無い(最後は 11/28 21:58:15。12/1 10:17 の時点で throttled=0x0)。12/1 22:28 までの読み取りで再発していない |
| 2026-11-28 22:00〜22:09 | backup001 の ICMP 応答なし | USB ケーブルの交換のための停止(21:58 に停止、22:09 に起動) | 対応なし。同日 23:29 のジョブによる再起動は行われなかった |
| 2026-11-29 0:31〜0:32 | ntp002・ntp003 の has been restarted | nas001b の 0:29 の定期再起動に伴う、NFS ブートのサーバーの強制的な再起動(docs/design/06_rundeck.md の 9章に記録済みの動き) | 対応なし |
| 2026-11-29 0:11〜0:12 | NVR500 の Unavailable by ICMP ping | NVR510 配下のスイッチのポートへの SNMP の問い合わせで、NVR510 が通信を処理しきれなくなっていた(7.2 の 2026-11-29 の行)。NVR500 と PLC の問題ではない | 2026-11-29 0:17 ごろに対応済み(スイッチのポートを監視の対象から外した) |
| 2026-11-30 1:06〜5:29 | NVR500 の Unavailable by ICMP ping | NVR510 と NVR500 の間の PLC の通信の途絶。NVR500 は停止・再起動していない | 利用者が PLC の電源の切→入で復旧させた。監視の変更なし |
| 2026-12-01 9:22 | gps001b の予定外の再起動(has been restarted) | 9:21:21 に、gps001b と、別のスイッチにつながる2台のポートが同時に link down した(NVR510 のログ)。配線作業はしていない。共通の電源側の瞬間的な乱れと推定(電源の直接の記録は無い) | 設定の変更なし |
| 2026-12-04 10:24 | gps001b の予定外の再起動(has been restarted) | gps001b の最後の記録は 10:17:01、起動は 10:23:13 ごろ。停止の操作・コマンド・Rundeck のジョブ・ログインの記録は無く、起動時の検査に「Dirty bit is set」(正常に停止していない)と記録されている。突然の停止で、原因は、給電の瞬断(公式の PoE インジェクター、その AC アダプター、LAN ケーブル、PoE HAT のどこか)か、OS の突然の停止のどちらか。区別できる記録が無い。gps001b の給電は、公式の PoE HAT と公式の PoE インジェクター(利用者の説明) | 設定の変更なし(生成AIの判断) |
| 2026-12-04 21:21〜23:49 | NVR500 の High ICMP ping loss、Unavailable by ICMP ping | NVR510 と NVR500 の間の PLC の不調(利用者の説明) | 利用者が PLC の電源の切→入で復旧させた。調査は不要(利用者の指摘)。監視の変更なし |
| 2026-12-09 18:20 | proxyvm001b の Eventlog Application error detected(ExPing.exe 1.33.0.0 の異常終了。例外コード 0xc0000005) | ExPing(利用者が手動で起動し、30分に1回、192.168.100.0/24 と 192.168.200.0/24 に ping を実行している)の内部の不具合。proxyvm001b のイベントログには、2025-02-24 から 31回の異常終了が残っている。終了する場所は ExPing.exe の中の6か所と Windows の部品5種類に散らばり、起動から終了までの時間は 9.5分〜11.9日で、決まった長さは無い。Zabbix の導入前から起きている。v1.33 は 2005年の公開で、直す手段は無い | 設定の変更なし。ログ監視から外さない(止まったことを知らせる記録のため)。ExPing が動いていない間の監視は追加しない(2026-12-12 利用者の回答) |
| 2026-12-10 1:16、12-13 0:14 | proxyvm001b の Disk is overloaded、Disk read request responses are too high(0 C: Q:) | Windows Update。12/10 は、0:59:49 に累積更新プログラム(KB5134642)のインストールが自動で始まった(イベントログ System)。12/13 は、更新のあとの再起動(利用者の作業)の間 | 設定の変更なし。Windows Update が動く時刻は決まっていないため、時間帯を決めた抑止はできない。どちらも警告で、負荷が下がると自動で解決する |
| 2026-12-12 13:48〜18:18 | NVR500 の High ICMP ping loss(3回)、Unavailable by ICMP ping(18:16:51〜18:18:51) | 調査していない(NVR500 の応答なしは原因調査をしない、という利用者の指示) | 監視の変更なし |
| 2026-12-13 0:08〜 | proxyvm001b の "NetTcpActivator" (Net.Tcp Listener Adapter) is not running | Windows Update のあとの起動(0:02:17)で、NetTcpPortSharing が 45秒以内に開始できず、それに依存する NetTcpActivator も開始できなかった。Windows は、起動時に開始できなかったサービスを自動では開始し直さない。同じ記録は 2024-07-10 から 14回あり、10回は第2火曜(更新プログラムの配信日)の当日〜5日後 | 利用者が 2026-12-13 11:35 ごろに Start-Service -Name NetTcpActivator で開始した(2つのサービスとも Running)。サービスの設定(開始の種類、制限時間)と Zabbix の設定は変更していない。同じ検知が出たときは、同じコマンドで開始する |
| 2026-12-19 10:41〜 | Zabbix server の Version has changed (new version: 8.0.0)(情報) | Zabbix サーバーを 7.0.32 から 8.0.0 に更新した(01_overview.md の 6章)。標準テンプレートは版の値を、変わらない間は1日に1回だけ保存するため、最長1日残る | 対応なし。今後も、Zabbix サーバーの版が変わったとき(定期パッケージ更新を含む)に出る。メールは送られない |
| 2026-12-19 11:32〜11:36 | proxyvm001b の Eventlog Application error detected(警告)、Zabbix agent is not available (for 3m)(軽度の障害。メールあり) | エージェントを MSI で 7.0.31 から 8.0.0 に置き換えた。古い版の削除のときにエージェントがイベントログへ1行を記録した(Failed to handle Windows service …)。置き換えの間と起動の直後に、サーバーからの問い合わせが3回続けて失敗し、サーバーが 11:32:39〜11:36:39 の間、問い合わせを止めた(11:36:58 に復旧)。エージェント・ファイアウォールの規則(Zabbix Agent 2 listen port)・設定に異常は無い | 対応なし(どちらも自動で解決)。エージェントを MSI で更新するたびに、同じ検知とメールが出る見込み。再開までに4分かかった理由は未確認 |
| 2026-12-19 12:09〜 | raspberrypi-desktop の Number of installed packages has been changed(警告) | 11:19:26 のエージェントの更新(zabbix-agent2 を 8.0.0 に)で、8.0 のエージェントが必要とするパッケージ libcares2 が1個、自動で追加された(raspberrypi-desktop の /var/log/dpkg.log と /var/log/apt/history.log で確認)。標準テンプレートはパッケージの個数を1時間ごとに数え、変わらない間は12時間に1回だけ保存するため、最長12時間残る | 対応なし(追加されたパッケージはそのまま使う)。メールは送られない |
| 2026-06〜 | raspberrypi-desktop の USB 接続の NIC(enx6c6e070e4048、r8152)が USB から切断されて再認識される(11月下旬から増加。12/1 は 8:13〜9:24 に 11 回) | bond0(active-backup)の予備系で、主系は内蔵の enp0s25 のため通信への影響は無い。自動サスペンドは無効で、省電力の設定が原因ではない。現物(NIC 本体・差し込み口・接続)の側 | 設定の変更なし。監視はそのまま。現物の対応を行うかは利用者が決める |
| 2026-12-20 14:26〜12-26 19:40 | cache001b・nas001b の Service systemd-timesyncd.service is not active(軽度の障害) | 12/20 のブレーカーダウンからの復旧時の起動で、/etc/rc.local(`#!/bin/sh -e`)が途中で終了した。cache001b は最初の ping が「ネットワークに届きません」、nas001b は `ntpdig: no eligible servers`。後ろにある systemd-timesyncd の起動などが実行されなかった(systemd-timesyncd は disabled で、rc.local が起動する)。cache001b は起動時の /nfs/script のマウントも失敗したままだった | 2026-12-26 に復旧。cache001b は `systemctl restart rc-local.service`、nas001b は `systemctl start systemd-timesyncd.service`(nas001b は、rc.local をやり直すと再起動用フラグ /var/tmp/reboot が消えるため、起動だけ)。起動時に rc.local が失敗したままになる点の対策は、09_autorestart.md の対象を広げる変更(2026-12-26 に反映。nas001b の rc-local.service も同日にやり直して正常に戻した) |
| 2026-12-26 14:04〜19:44 | raspberrypi-desktop の Rundeck job failed: package/update-4sat-1400(軽度の障害) | cache001b で `/usr/local/script/package_update.sh: not found`(終了コード 127)。上の行のとおり、cache001b に /nfs/script がマウントされていなかった。raspberrypi-zabbix は成功 | 2026-12-26 に復旧。cache001b の rc-local.service のやり直しでマウントされたあと、ジョブを cache001b だけに対して実行し直して成功(実行番号 5996)。障害は解決 |
| 2026-12-20 14:27〜12-26 19:56 | dhcp001b の System time is out of sync(警告) | /etc/systemd/timesyncd.conf の NTP サーバーの指定が `NTP=NTP=ntp.raspberrypi.local` と誤っていて、systemd-timesyncd が一度も同期していなかった(同期の記録が無い)。ふだんは起動時の rc.local の ntpdig が時計を合わせていたが、12/20 の起動では ntpdig が失敗し、RTC の読み取りも失敗(hwclock が「無効な引数」)したため、約137秒の遅れが残った。誤りが入った時期は不明。ほかの9台(nas001b、web001b、web002b、dns001b、dns002b、cache001b、proxy001b、backup001、raspberrypi-desktop)の NTP= の行は正しい | 2026-12-26 に復旧。`ntpdig -4 -S ntp.raspberrypi.local` で時計を修正、`hwclock -w` で RTC に書き込み(読み取りは正常に戻った)、timesyncd.conf の行を `NTP=ntp.raspberrypi.local` に修正して再起動(192.168.200.13 と同期。変更前は /etc/systemd/timesyncd.conf.bk20261226) |
| 2026-12-20 14:28〜21:38、23:59〜12-21 1:02 | ntp004 の Service chrony.service is not active、gps001b の再起動と gpsd・chrony の停止 | ntp004 は 12/20 の復旧時の起動で rc-local.service が失敗している(上の行と同じ起動時の失敗)。gps001b は、gpsd が起動しないため利用者が OS を再起動したもの(メンテナンス時と同じ流れ) | 対応なし(解決済み) |
| 2026-12-31 14:00〜15:34 | raspberrypi-desktop の Rundeck job failed: パッケージ更新/アップグレード_月末日_14:00_raspberrypi-zabbix,cache001b(軽度の障害) | raspberrypi-zabbix で `/usr/local/script/package_fullupdate.sh: not found`(終了コード 127。実行番号 7778)。12/29 20:33 の起動が、ネットワーク断の復旧(20:38)より前で、nfs-script.mount が時間切れで failed になり、/nfs/script がマウントされないままだった(rc-local.service は active)。cache001b は成功 | 2026-12-31 に復旧。raspberrypi-zabbix で `systemctl start nfs-script.mount` のあと、ジョブを raspberrypi-zabbix だけに対して実行し直して成功(実行番号 7790)。同日に、ジョブの対象17台と raspberrypi-desktop を読み取り、ほかに外れているホストは無かった(nas001b と backup001 は nfs-script.mount を使っていない。どちらも /usr/local/script は /nfs/script へのリンクで、backup001 は nas001b の /nfs 全体を、nas001b は自分のディスクを、nfs.mount で /nfs にマウントしている)。マウントが外れても、ジョブが失敗するまで気づけない(12/26 の cache001b に続き2回目)ため、テンプレート Base-nfs-script を追加して16台にリンクし、障害「Service nfs-script.mount is not active」(軽度の障害。メールが送られる)が出るようにした。同日に、テンプレート Base-nfs-mount(nfs.mount)を追加して backup001 と nas001b にリンクし、Linux の18台すべてを同じ監視にした |
| 2026-12-27 01:57〜12-31 15:35 | raspberrypi-desktop の Rundeck job running: reboot/flag-reboot-sun-0158(情報)が残った | このジョブは raspberrypi-zabbix を 1:59 に再起動する。ジョブの成功の通知が Zabbix サーバーの停止中に送られ、届かなかった(ジョブは成功。実行番号 6051)。同日 10:34 にジョブの名称を日本語に変えたため、以後の通知では古い名称の障害が解決しない | 2026-12-31 に、humidai002 から同じ形の成功の値を Zabbix の API(history.push)で送り、解決。raspberrypi-zabbix を再起動するジョブでは、同じ名称の次の通知が届くまで表示が残るため、同日に、送れなかった通知を送り直すようにプラグインを変更した(06_rundeck.md の 11.3) |
| 2026-12-29 10:32〜20:38 | raspberrypi-desktop の Load average is too high(13回) | 12/29 10:22〜20:38 のネットワーク断で nas001b(192.168.200.7)に届かず、`hard` でマウントしている /nfs/script を読もうとした処理が応答待ちで止まった(カーネルの記録「nfs: server 192.168.200.7 not responding」が 10:23:36 から)。負荷の平均は待ち状態の処理も数えるため、5分平均が 10:20 の 0.11 から 10:43 に 6.0 になり、20:37 まで 6.05 前後、20:38 から下がった。CPU 使用率はユーザー 0.4%・システム 0.2%・入出力待ち 0.05% 前後のまま。待っていた処理は特定していない。同じ時間帯に Zabbix server、dns001b、gps001b、ntp001 でも同じ検知(各ホストの記録は読んでいない) | 対応なし(設定は変更しない)。ネットワーク断の復旧と同時に解決 |
| 2027-01-01 6:48〜9:12 | NFS ブートの7台(ntp002・ntp003・ntp004・web001b・web002b・dhcp001b・wap001b)と backup001 の Zabbix agent is not available(6:48〜6:53)、web001b・web002b・wap001b・dhcp001b の Unavailable by ICMP ping(6:49〜6:53)、dns001b・dns002b・proxy001b・gps001b の Load average is too high(6:57〜7:05)。Rundeck のジョブ3つ(6:59 の GPS定期処理、7:00 の proxy001b のバックアップ、8:00 のログアーカイブ)が実行中のまま止まった | nas001b の NFS サーバーが、自分自身の応答を待って止まった。6:00 の「バックアップ_毎月1日_06:00_nas001b」の backup_file.sh は、25行目で nas001b 自身にも 192.168.200.7:/backup を /backup に NFS でマウントする。235行目の取り外しが 6:00:18 に `umount.nfs4: /backup: device is busy` で失敗し、マウントが残った(スクリプトは常に exit 0 のため、ジョブは成功)。6:46 ごろ、rpc.mountd が /backup への statfs(nfs4_proc_statfs)で NFS サーバー(自分自身)の応答待ちになり、nfsd 16本のうち14本が rpc.mountd の応答待ち(cache_check_rcu)になって、どの接続元にも応答しなくなった(6:49:06 からカーネルの記録「nfs: server 192.168.200.7 not responding」)。ディスク(sda・sdb・sdc)・メモリ・NIC に異常の記録は無い。取り外しが busy になった原因は未確定。2026-12-01 の同じジョブ(実行番号 2157)では失敗していない。記録で分かる違いは、同じ 6:00 に backup001 で dhcp001b のバックアップ(実行番号 8597、6:00:00〜6:00:24)が動いていたこと。この時刻は 2026-12-27 に生成AIが決めたもので、nas001b の 6:00 と重なることを確かめていなかった。dhcp001b の NFS ブートへの移行は原因ではない | 9:09 に nas001b で `umount -c -f -l /backup` を実行。rpc.mountd と nfsd が応答を再開し、NFS ブートの7台は自力で起動して、9:12 までに全台の応答が戻った(電源の操作なし)。止まっていたジョブは、GPS定期処理(9:09:43)と proxy001b のバックアップ(9:10:00)が成功、ログアーカイブは 9:17:04 に終了(失敗の検知なし)。再発防止: nas001 では /backup のマウントと取り外しを行わないように backup_file.sh を変更した(06_rundeck.md の 13章)。dhcp001b のバックアップのジョブを 6:30 に移した(vars/rundeck_jobs.yml) |
| 定期処理のたび | has been restarted、Service … is not active、UDP port 123 is not listening、Number of installed packages has been changed、Operating system description has changed、wap001b の Interface usb0: Link down | 定期パッケージ更新と定期再起動。障害は自動で解決する | 2026-12-02 に、定期再起動の時間帯をメンテナンス期間に登録した(3.2。生成AIの設計)。パッケージ更新のあとの2種類(Number of installed packages has been changed、Operating system description has changed)は、2027-01-02 にメンテナンス期間 pkgupdate-sat-eom-1155 で抑止した(3.3) |

- raspberrypi-desktop では、OS の自動更新(unattended-upgrade)が Java などを更新すると、needrestart が rundeckd を自動で再起動する(2026-11-20 6:53 の記録で確認)。その時刻に実行中のジョブがあった場合の動きは未確認
