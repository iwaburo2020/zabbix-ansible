# 09. サービスの自動再起動(Zabbix の自動アクション)

設計・設定値は生成AIの設計で、利用者が承認した事項ではない。作業は利用者が実施し、結果の照合は生成AIが行った。

## 1. 目的と動き(2026-12-20 に追加)

- 目的: 監視しているサービスが予定外に止まったとき、人が気づいて操作するまで止まったままになる時間をなくす
- 動き
  1. サービスが止まると、障害「Service <ユニット名> is not active」(軽度の障害)が出て、障害のメールが送られる(今までどおり)
  2. 同時に、Zabbix がそのホストのエージェントに `sudo -n /usr/bin/systemctl restart <ユニット名>` を実行させる。実行は1回だけで、繰り返さない
  3. 起動すると障害が解決し、解決のメールが送られる
  4. 起動しなかった場合は、障害が残ったままになる
- 画面: 「監視データ」→「障害」の、その障害の「アクション」の欄に、コマンドを実行した記録が出る。記録は「エージェントにコマンドを渡せたか」で、サービスが起動したかは障害の解決で分かる(Zabbix は結果を待たずに実行させる)
- メンテナンス期間(定期再起動の時間帯)には実行しない(メール通知と同じ設定)。期間が終わった時点でまだ止まっていれば、そのとき実行する

## 2. 対象

### 2.1 対象にしているもの

| ホスト | 役割のサービス | 時刻同期・起動時の処理 | 追加日 |
|---|---|---|---|
| proxy001b | squid.service(2026-12-20) | systemd-timesyncd.service、rc-local.service | 2026-12-26 |
| nas001b | smbd.service、nmbd.service、nfs-mountd.service、nfs-server.service | systemd-timesyncd.service、rc-local.service | 2026-12-26 |
| web001b | apache2.service | systemd-timesyncd.service、rc-local.service | 2026-12-26 |
| web002b | nginx.service | systemd-timesyncd.service、rc-local.service | 2026-12-26 |
| dns001b、dns002b | named.service | systemd-timesyncd.service、rc-local.service | 2026-12-26 |
| cache001b | unbound.service | systemd-timesyncd.service、rc-local.service | 2026-12-26 |
| dhcp001b | kea-dhcp4-server.service、kea-ctrl-agent.service、isc-stork-agent.service、isc-stork-server.service、postgresql@17-main.service | systemd-timesyncd.service、rc-local.service | 2026-12-26 |
| wap001b | hostapd.service | - | 2026-12-26 |
| backup001 | - | systemd-timesyncd.service、rc-local.service | 2026-12-26 |

- 定義: vars/zabbix_autorestart.yml。10台、34組(スクリプトは17個)
- 役割のサービスは、役割のテンプレート(Role-)の units で監視しているもの
- systemd-timesyncd.service と rc-local.service は、利用者の指定で加えた(2026-12-21 に指定、2026-12-26 に反映)。対象は、テンプレート Time-timesyncd を付けている Raspberry Pi OS の9台
- rc-local.service は、それまで監視していなかった。テンプレート Base-rc-local を追加して同じ9台にリンクし、障害「Service rc-local.service is not active」(軽度の障害。メールが送られる)が出るようにした
- proxy001b の squid.service は、systemd の自動再起動の設定が無い(Restart=no。2026-12-20 に読み取り)。ほかのサービスの Restart= の設定は読み取っていない

### 2.2 systemd-timesyncd.service と rc-local.service を加えた理由

- この環境の Raspberry Pi OS のホストは、systemd-timesyncd を OS の起動では始めない設定(disabled)にして、起動時の /etc/rc.local から起動している(初期構築の定義 RaspberryPi_script の raspi-setup/roles/add_set)
- /etc/rc.local(先頭は `#!/bin/sh -e`)は、ルーターへの ping → `ntpdig -4 -S ntp.raspberrypi.local`(時刻合わせ)→ `systemctl start systemd-timesyncd` → /home/script/chk_mnt.sh → /var/tmp/stop・/var/tmp/reboot の削除 → rsyslog の再起動、の順に実行する(2026-12-26 に9台の中身を playbook で読み取った。proxy001b、web001b、web002b、dns001b、cache001b、dhcp001b は同じ内容)
- `-e` のため、ntpdig が失敗すると、その行で終了する。後ろの処理(systemd-timesyncd の起動など)は実行されず、rc-local.service は failed になる
- 2026-12-20 のブレーカーダウンからの復旧時の起動で起きた(04_monitoring.md の 7.3): nas001b は `ntpdig: no eligible servers`、cache001b は最初の ping の失敗で /etc/rc.local が終了し、rc-local.service が failed、systemd-timesyncd.service は止まったままになった。Zabbix には「Service systemd-timesyncd.service is not active」が出たまま、2026-12-26 に手で復旧するまで残った
- 動き
  - systemd-timesyncd.service: 止まっていたら1回起動し直す。起動すれば、NTP サーバーへの問い合わせは systemd-timesyncd が自分で繰り返す
  - rc-local.service: failed になったら、/etc/rc.local を最初からやり直す。NTP サーバーがまだ応答しないと同じ理由で失敗するため、解決するまで10分おきに6回まで(約1時間)やり直す(vars の zabbix_autorestart_retry)

### 2.3 対象にしていないもの

監視はしているが、自動再起動はしない。止まったときは、今までどおり障害とメールで知らせるだけになる。

| ホスト | ユニット | 理由 |
|---|---|---|
| raspberrypi-zabbix | zabbix-server.service、apache2.service | Zabbix 自身。止まると、再起動を実行するものが無い |
| raspberrypi-desktop | postgresql@18-main.service、systemd-timesyncd.service | Zabbix のデータベースのホスト。データベースが止まると Zabbix が障害を処理できない。Ubuntu で、sudo の動きを確かめていない |
| cache001b | pihole-FTL.service | 毎月1日 3:05 の更新のジョブ(pihole -up)が、更新の途中で止めるため。更新中に起動し直すと、更新を妨げる |
| gps001b | gpsd.service | gpsd は OS の起動では始めず、毎時59分の system_restart.sh が、起動から1時間以上たっているときに、chrony の設定を GPS 用に切り替えるのと同時に起動する。Zabbix が先に起動すると、この順番を崩す |
| Time-chrony のホスト(ntp001〜ntp004、gps001b、wap001b、raspberrypi-zabbix、logbackup001) | chrony.service(chronyd.service)、rc-local.service | 利用者の指定に含まれていない。gps001b は /etc/rc.local が chrony の設定を GPS なしのものに戻して起動するため、やり直すと GPS 用の設定が外れる。ほかのホストの /etc/rc.local は読み取っていない |
| logbackup001 | rsyslog.service | AlmaLinux。SELinux が、エージェントからの sudo を止めるかを確かめていない |
| proxyvm001b | Windows のサービス | この仕組みは systemd のサービス用 |

## 3. 知っておく点

- 手で止めたサービスも起動し直される。作業のためにサービスを止めるときは、先に Zabbix の「通知」→「アクション」→「トリガーアクション」で、そのアクション(「自動再起動 <ホスト> <ユニット名>」)を無効にする。作業が終わったら有効に戻す。playbook を実行すると、無効にしたアクションは有効に戻る
- 止まった原因は直らない。同じ原因で起動に失敗する場合は、障害が残る
- パッケージの更新のジョブがサービスを入れ替えている間に監視が当たると、Zabbix も起動し直す(再起動が1回増えるだけ)
- dhcp001b で postgresql@17-main.service と、それを使うサービスが同時に止まると、再起動はそれぞれ1回ずつ同時に実行される。データベースより先に起動しようとして失敗したサービスは、障害が残る(kea-dhcp4-server.service がデータベースを使っているかは確かめていない)
- nas001b の nfs-server.service が起動し直されると、NFS ブートの5台(ntp002、ntp003、ntp004、web001b、web002b)の読み書きは、その間だけ待たされる(止まっている間は、もともと待たされている)
- rc-local.service のやり直しは、/etc/rc.local の全部の処理をもう一度実行する。/var/tmp/reboot(パッケージの更新のあとに作られる、再起動の目印)も削除される。やり直しが起きるのは、起動時の /etc/rc.local が失敗した直後の約1時間だけ
- 9台の /etc/rc.local のうち、内容が違うもの(2026-12-26 の読み取り): nas001b は chk_mnt.sh の実行が無い。dns002b は ntpdig の行が `ntpdig -4 -S ntp.jst.mfeed.ad.jp || true`(失敗しても続ける)。backup001 は、先頭で usb0 のアドレスを待って既定の経路を足し(`|| true`)、ping は 192.168.200.1 へ5回(`|| true`)、systemd-timesyncd の起動のあとに hwclock_sync.service を起動する。9台とも、やり直すと /var/tmp/stop・/var/tmp/reboot を削除する
- パッケージ更新から定期再起動までの間(第2土曜・第4土曜・月末日の更新のあと、翌日の再起動まで)に rc-local.service が failed になってやり直されると、/var/tmp/reboot が消える。23〜29日の日曜は make_flagfile.sh を実行しない(proxy001b を除く)ため、その回の定期再起動は行われない(06_rundeck.md)

## 4. 構成

| 場所 | 内容 |
|---|---|
| Zabbix のスクリプト | 「Restart <ユニット名>」。エージェントで実行、アクションの実行内容用 |
| Zabbix のアクション | 「自動再起動 <ホスト> <ユニット名>」。条件はホストと障害名。実行は1回目のステップだけ(rc-local.service は、解決するまで10分おきに6回まで)。メール通知のアクション「メール通知(軽度の障害以上)」は変更していない |
| 対象のホストの /etc/zabbix/zabbix_agent2.d/autorestart.conf | 再起動のコマンドだけを許可し(AllowKey)、それ以外のコマンドの実行は拒否する(DenyKey=system.run[*])。既存の設定ファイルは編集していない |
| 対象のホストの /etc/sudoers.d/zabbix-autorestart | zabbix ユーザーに、再起動のコマンドだけを root として実行することを許可する |

- エージェントは、初期値ではサーバーからのコマンドの実行をすべて拒否する。system.run の規則を1つでも書くと、初期値の「すべて拒否」は自動では付かないため、DenyKey を明示している(エージェント2 の 8.0 の設定ファイルの説明)
- Zabbix サーバーの設定(EnableGlobalScripts)は変更していない。この設定は Zabbix サーバー上で実行するスクリプト用で、エージェントで実行するスクリプトには関係しない

## 5. 反映と対象の追加

- 反映: `ansible-playbook zabbix_autorestart.yml`(1つ目の play がエージェントの設定、2つ目の play が Zabbix の登録)。エージェントが追加の設定で起動しなかった場合は、配置したファイルを外して元の設定で起動し直す
- 配置の前の検査(2026-12-26 に追加。読み取りだけ): /usr/bin/systemctl と /usr/bin/sudo がある、/etc/sudoers が /etc/sudoers.d を読み込む、zabbix_agent2.conf が zabbix_agent2.d の *.conf を読み込む、autorestart.conf 以外に AllowKey・DenyKey の行が無い、(rc-local.service を対象にしているホストは)/etc/rc.local が実行できる。1台でも満たさないと、どのホストにも何も配置せず、Zabbix への登録もせずに失敗で終わる(any_errors_fatal)
- 配置のあとの検査(2026-12-26 に追加): zabbix ユーザーが再起動のコマンドを sudo で実行できるかを `sudo -n -l` で問い合わせる(コマンドは実行しない)
- 反映のときに起きること: 設定ファイルを配置・変更したホストで、zabbix-agent2 が1回再起動する。監視しているサービスの再起動・停止は無い
- 対象の追加: vars/zabbix_autorestart.yml にホストとユニットを足し、ホストを増やすときは zabbix_autorestart.yml の1つ目の play の hosts にも足す。ユニットは、独自テンプレートの units で監視しているものにする。rc-local.service を足すホストには、テンプレート Base-rc-local もリンクする(roles/zabbix_hosts/defaults/main.yml)
- 対象の削除: vars から外して playbook を実行しても、Zabbix のスクリプトとアクションは消えない。Zabbix の画面で、アクション、スクリプトの順に削除する

## 6. 動きの確認(2026-12-20 に実施)

proxy001b で squid.service を手で止め、人が操作せずに起動し直されることを確かめた。

| 時刻 | 起きたこと | 根拠 |
|---|---|---|
| 22:42:24 | squid.service を止める操作 | sudo の記録(pi) |
| 22:42:55 | 停止が完了(squid は、接続が終わるのを30秒待ってから止まる) | squid.service の記録 |
| 22:43:18 | zabbix ユーザーが `/usr/bin/systemctl restart squid.service` を root として実行 | sudo の記録(zabbix) |
| 22:43:18 | squid.service が起動し、8080番で待ち受け | squid.service の記録 |

- 止める操作から起動まで54秒、停止の完了から起動まで23秒
- 再起動のコマンドの実行は1回だけ
- 判定: 設計どおり

このときの Zabbix の通知の記録(Zabbix API の alert.get。どれも結果は成功で、エラーなし)

| 時刻 | 通知 |
|---|---|
| 22:43:18 | 再起動のコマンドを実行 |
| 22:43:18 | 障害のメール「[Zabbix] 障害: proxy001b Service squid.service is not active」を送信 |
| 22:44:18 | 解決のメール「[Zabbix] 解決: proxy001b Service squid.service is not active」を送信 |

- この記録で分かるのは、Zabbix がメールを送信できたところまで。受信箱に届いたかは、この記録には出ない

## 7. 対象を広げた変更の反映(2026-12-26)

- 反映の前の作業: 9台の rc-local.service の状態を読み取った。failed は nas001b だけ(12/20 の起動時の失敗のまま)。nas001b は /var/tmp/reboot があったため、`systemctl restart rc-local.service` のあとに make_flagfile.sh で作り直した(やり直しは成功。前後ともフラグあり)。ほかの8台は active で、何も実行していない
- playbook の結果: zabbix_autorestart.yml は1回目に10台とも changed=3・失敗なし、localhost は changed=49(スクリプト16個、アクション33個の追加)。zabbix_templates.yml は Base-rc-local だけ changed、zabbix_hosts.yml は9台が changed。3つとも2回目は changed=0・失敗なし
- 反映の6分後の Zabbix の発生中の障害: 16台の「Number of installed packages has been changed」(当日の定期パッケージ更新)だけ。rc-local.service・systemd-timesyncd.service の障害は無い
- playbook の中で確かめていること: 10台それぞれで、エージェントが追加の設定で起動していること、zabbix ユーザーが対象のユニットの再起動のコマンドを sudo で実行できること
- 確かめていないこと: 今回加えた33組を実際に止めて(failed にして)、起動し直されること(実際に止めて確かめたのは proxy001b の squid.service だけ)。仕組みは同じで、違うのはホストとユニット名だけ。rc-local.service の「10分おきに6回まで」の繰り返しも、実際の動きは確かめていない
