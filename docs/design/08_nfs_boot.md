# 08. dhcp001b・wap001b を NFS ブートに移すときの影響(2026-12-20 の調査)

移行の予定は無い(2026-12-19 の利用者の方針)。移すときに必要になる変更を記録する。(2026-12-27 追記: dhcp001b は 2026-12-27 に移した。記録は 7章。wap001b は 2026-12-31 に移した。記録は 8章)調査は生成AIが行い、実機の読み取りは利用者が実行した。実機は変更していない。

対象にした範囲: Zabbix エージェントが導入済みの状態で移すことによる影響と、Ansible・Rundeck の接続設定。nas001b の停止・再起動に連動して止まること、サーバー上のサービスが動くことは、利用者が認識済みのため対象にしていない。

## 1. 結論

| 項目 | 影響 | 必要な変更 |
|---|---|---|
| Ansible の SSH 接続設定 | なし | なし |
| Rundeck の SSH 接続設定 | なし | なし |
| Zabbix のホスト登録・エージェントの設定 | なし | なし |
| ログ監視(/var/log/syslog の読み取り) | dhcp001b は、移行直後から読めなくなる | dhcp001b を移す前に、nas001b に uid 106 のユーザーを追加(3章) |
| ディスク使用率 | 「FS [/]」の項目が無効になり、7日後に履歴ごと削除される | ホストマクロを付けて /boot/firmware を監視する(4章) |
| メンテナンス期間 | nas001b の再起動の時間帯の対象に入っていない | 対象に追加(5章) |
| Rundeck のバックアップのジョブ | 自分自身でバックアップするジョブのまま | 既存の5台と同じ形への切り替え(6章) |

## 2. SSH 接続(変更は不要)

- Ansible の接続先の定義は、host_vars の IP アドレス(dhcp001b は 192.168.200.21、wap001b は 192.168.200.22)とユーザー pi だけ。NFS ブートの既存の5台(ntp002、ntp003、ntp004、web001b、web002b)の host_vars にも、IP アドレス以外の接続設定は無い
- 条件: IP アドレスが変わらないこと、移行後の / に今の /etc/ssh のホスト鍵と /home/pi/.ssh/authorized_keys が引き継がれること。ホスト鍵が変わった場合だけ、humidai002 の known_hosts の該当行の削除が要る
- Rundeck のノードの定義は inventory から作っている。Rundeck 用の公開鍵は /home/pi/.ssh/authorized_keys にあり、/ と一緒に移る。Rundeck はホスト鍵を照合しない設定(接続プラグイン sshj-ssh の初期値。プロジェクトの定義で有効にしていない)

## 3. ログ監視と zabbix ユーザーの uid

- nas001b の NFS サーバーは、接続元のユーザーの所属グループを nas001b 自身の /etc/passwd・/etc/group で判定する(zabbix_nfs.yml の説明)。NFS ブートのホストの zabbix ユーザーと同じ uid のユーザーが nas001b にあり、adm に所属していないと、エージェントは /var/log/syslog を読めない
- 既存の5台は、移行後にエージェントを導入し、そのときに対応している。dhcp001b・wap001b はエージェントが動いたまま移るので、移す前に対応しておく
- 2026-12-20 の読み取り

| ホスト | zabbix の uid | nas001b の同じ uid のユーザー | 判定 |
|---|---|---|---|
| wap001b | 105 | zabbix105(adm に所属) | 変更は不要 |
| dhcp001b | 106 | なし(nas001b で 106 は未使用) | 追加が要る |
| nas001b | 104 | - | - |

- dhcp001b を移す前に行うこと: roles/zabbix_nfs/defaults/main.yml の zabbix_nfs_uids に 106 を加え、playbook zabbix_nfs.yml を実行する(nas001b にユーザー zabbix106 ができる)

### 3.1 dhcp001b の移行(2026-12-27)で分かったこと

- dhcp001b を NFS ブートで起動したところ、PostgreSQL(postgresql@17-main)が「秘密鍵ファイル "/etc/ssl/private/ssl-cert-snakeoil.key" にアクセスできませんでした: 許可がありません」で起動に失敗した
- 原因は上と同じ仕組み。このファイルは root:ssl-cert(gid 106)の 640 で、dhcp001b の postgres(uid 105)は ssl-cert に所属して読んでいる。nas001b では uid 105 はユーザー zabbix105 で、gid 106 のグループに所属していない(gid 106 のグループ自体が無い)ため、読めなかった
- 対応: nas001b にグループ nfsgid106(gid 106)を作り、zabbix105 を所属させた。あわせて、dhcp001b の zabbix(uid 106)のためのユーザー zabbix106 を作った(roles/zabbix_nfs/defaults/main.yml の zabbix_nfs_uids と zabbix_nfs_gid_groups、playbook zabbix_nfs.yml)
- この対応で、ほかの NFS ブートのホストでも、uid 105 のユーザー(zabbix)は、そのホストの gid 106 のグループの権限でファイルを読めるようになる
- NFS ブートに移すホストでは、サービスのユーザーが「所属グループの権限で読むファイル」を持っていないかを、移行の前に確かめること(`id <ユーザー>` の groups と、nas001b の同じ uid のユーザーの所属グループを比べる)

## 4. ディスク使用率

- 標準テンプレートのファイルシステムの自動検出は NFS を対象にしない。移行後、1時間以内に / が検出されなくなり、「FS [/]」の項目と障害の条件はすぐに無効になり、7日後に履歴ごと削除される(Zabbix の初期値)。障害は出ない
- 移すときに行うこと: roles/zabbix_hosts/defaults/main.yml の2台に `macros: *nfs_boot_macros` を足し、playbook zabbix_hosts.yml を実行する。microSD の /boot/firmware の項目ができ、Global view の「ディスク使用率(/boot/firmware)」に値が出る(02_hosts.md の 2章)
- / の保存先(nas001b の /nfs)の容量は、nas001b の「FS [/nfs]」で監視している
- microSD を取り外す場合は、microSD のディスクの項目(読み書きの量など)も同じ流れで無効・削除になる
- nas001b には、/nfs/dhcp001・/nfs/wap001 の空のディレクトリがある

## 5. メンテナンス期間

- nas001b の再起動の時間帯(reboot-sun-1st-0027。日曜・毎月1日 0:27 から 25分)の対象は、nas001b と既存の5台。移したホストを対象に加える(roles/zabbix_maintenance/defaults/main.yml)
- wap001b を移す場合は、wap001b を経由して監視している backup001 も、同じ時間帯の対象に加える
- 2台の今の定期再起動の時間帯(dhcp001b は 3:57 から、wap001b は 23:27 から・23:57 から)は変わらない

## 6. Rundeck のジョブ

- パッケージ更新と再起動のジョブは、変更不要
- バックアップは、今は2台が自分自身で実行している(`backup-1st-0100` に wap001b、`backup-1st-0500` に dhcp001b)。既存の5台にはこの形のジョブが無く、backup001 上の `backup_file_nfs.sh <ホスト>` で取得している(`backup-nfs-<ホスト>-1st-<時刻>`)
- 移すときは、2台も同じ形に切り替える(vars/rundeck_jobs.yml)。`backup_file_nfs.sh` の中身はリポジトリに無く、2台を引数に取れるかは未確認

## 7. dhcp001b の移行の記録(2026-12-27)

移行の方法は利用者が示したもの(既存の5台と同じ方法)。コマンドと Zabbix・Rundeck 側の変更は生成AIが作り、実機の作業は利用者が行った。機器の構成は、利用者が実機で読み取った表示から書いている。

### 7.1 実機の構成(2026-12-27 の読み取り)

| ホスト | 機種 | NIC | "/" |
|---|---|---|---|
| web001b(手本) | Raspberry Pi 4B | eth0 オンボード(bcmgenet)192.168.100.24、eth1 USB(ax88179_178a)192.168.200.24 | 192.168.100.7:/nfs/web001 |
| dhcp001b(OS のホスト名は dhcp001) | Raspberry Pi 4B | eth0 オンボード(bcmgenet)192.168.100.21(既定の経路 192.168.100.1)、eth1 USB(ax88179_178a)192.168.200.21 | 移行前は microSD の /dev/mmcblk0p2、移行後は 192.168.100.7:/nfs/dhcp001 |
| wap001b(OS のホスト名は wap001) | Raspberry Pi 5 | eth0 オンボード(macb)192.168.100.22(既定の経路 192.168.100.1)、eth1 PCIe(r8169)アドレスなし(br0 の一員)、eth2 PCIe(r8169)192.168.200.22、br0 192.168.100.29、wlan0 内蔵無線(hostapd)、usb0 USB(cdc_ether)192.168.250.2/30・10.12.194.5/28(backup001 との接続) | microSD の /dev/mmcblk0p2(未移行) |
| nas001b | - | eth0 192.168.100.7、eth1 192.168.200.7 | /nfs は /dev/sdb1 |

- dhcp001b は /dev/sda1 を /mnt/usbssd にマウントしている(PostgreSQL のデータ /mnt/usbssd/postgresql/17)。NFS には移していない
- dhcp001b の NetworkManager の接続の定義 eth0 は、192.168.100.21/24・ゲートウェイ 192.168.100.1 で、cmdline.txt の ip= の値と同じ
- Raspberry Pi のカーネルは、NFS(CONFIG_NFS_FS、CONFIG_ROOT_NFS)とオンボード NIC(CONFIG_BCMGENET、CONFIG_MACB)を本体に組み込んでいる(raspberrypi/linux の rpi-6.18.y の bcm2711_defconfig・bcm2712_defconfig)。USB と PCIe の NIC(ax88179_178a、r8169)はモジュール

### 7.2 利用者の移行の方法

- NFS ブートは、オンボード NIC のネットワークでだけ起動できる(ntp00X は 192.168.200.X、web001・web002 は 192.168.100.X をマウントしている)
- "/" のコピーのため、対象のサーバーは停止する(wap001b のときは、その影響で backup001 も停止する)
- 対象のサーバーの microSD を nas001b に接続してマウントし、rsync で nas001b の /nfs/<名前> にコピーする
- コピーの間に nas001b の /etc/exports を直し、コピーのあとで cmdline.txt を NFS ブートの内容に変える
- 作業の前に、Zabbix のメンテナンス期間を登録する

### 7.3 行ったこと

| 順 | 場所 | 内容 |
|---|---|---|
| 1 | dhcp001b | /etc/initramfs-tools/initramfs.conf を MODULES=dep から MODULES=most に変更(コピーは initramfs.conf.bk20261227)。生成AIが update-initramfs -u -k all も手順に入れたが、移行には不要だった(今までの移行では行っていない、と利用者が指摘。作り直しは正常に終わり、害は無い) |
| 2 | dhcp001b | /boot/firmware/cmdline.txt のコピー(cmdline.txt.bk20261227)と、NFS ブート用の cmdline.txt.nfs の作成 |
| 3 | humidai002 | Zabbix のメンテナンス期間 nfs-boot-dhcp001b(dhcp001b、4時間)を API で登録 |
| 4 | dhcp001b | 停止。microSD を nas001b に接続 |
| 5 | nas001b | `mount -o ro /dev/disk/by-partuuid/283fe9a0-02 /mnt/sd1`、`rsync -aHAXx --numeric-ids /mnt/sd1/ /nfs/dhcp001/`(100,521 個、8,576MB、終了コード 0) |
| 6 | nas001b | /etc/exports の /nfs/dhcp001 の行の接続元を 192.168.200.21 から 192.168.100.21 に変更(コピーは /etc/exports.bk20261227)、`exportfs -ra` |
| 7 | nas001b | microSD の起動用の領域(283fe9a0-01)の cmdline.txt を cmdline.txt.nfs の内容に置き換え |
| 8 | dhcp001b | microSD を戻して起動(13:58 に nas001b が 192.168.100.21 からのマウントを受け付けた) |

- 移行後の cmdline.txt(1行): `console=serial0,115200 console=tty1 root=/dev/nfs nfsroot=192.168.100.7:/nfs/dhcp001,rsize=32768,wsize=32768,tcp,vers=3 rw ip=192.168.100.21:192.168.100.7:192.168.100.1:255.255.255.0:dhcp001:eth0:off:192.168.100.18:192.168.100.19 rootfstype=ext4 fsck.repair=yes rootwait cfg80211.ieee80211_regdom=JP ds=nocloud;i=rpi-imager-1775297297421 ipv6.disable=1`
- microSD の "/"(283fe9a0-02)は消していない。cmdline.txt を cmdline.txt.bk20261227 に戻すと、移行前の状態で microSD から起動する
- /etc/fstab の microSD の "/" の行は、web001b と同じく残したまま

### 7.4 起動後に出た問題と対応

- PostgreSQL が起動に失敗した。原因と対応は 3.1(nas001b にグループ nfsgid106 とユーザー zabbix106 を追加、site-services を起動し直し)
- 対応後、site-services、kea-dhcp4-server、kea-ctrl-agent、isc-stork-agent、isc-stork-server、postgresql@17-main、zabbix-agent2 は active。zabbix ユーザーは /var/log/syslog を読める

### 7.5 Zabbix・Rundeck 側の変更

- ディスク監視: dhcp001b に macros: *nfs_boot_macros を付けた(roles/zabbix_hosts/defaults/main.yml)。/boot/firmware を監視する(4章)
- メンテナンス期間: reboot-sun-1st-0027(nas001b の再起動の時間帯)の対象に dhcp001b を加えた(5章)。dhcp001b 自身の定期再起動(3:59)の時間帯は変えていない
- バックアップのジョブ: dhcp001b 自身で backup_file.sh を実行する形(毎月1日 5:00)から、backup001 上で `backup_file_nfs.sh dhcp001` を実行する形(毎月1日 6:00。既存の5台の 3:30〜5:30 の次の枠。時刻は生成AIの設計)に変えた(6章)。backup_file_nfs.sh は引数の名前(nas001b のディレクトリ名)を取り、ホスト名ごとの分岐は無い(2026-12-27 に利用者が読み取り)
- dhcp001b は、nas001b の定期再起動(日曜・毎月1日 0:29)に伴って再起動することがある(既存の5台と同じ)。その間は DHCP が止まる
- 2027-01-01 の追記: バックアップのジョブの時刻を、毎月1日 6:00 から 6:30 に変えた。6:00 は nas001b 自身のバックアップ(バックアップ_毎月1日_06:00_nas001b)と同じ時刻で、2026-12-27 に生成AIが時刻を決めたとき、ほかのジョブと重ならないことを確かめていなかった。NFS ブートへの移行そのものは、2027-01-01 の NFS の停止の原因ではない(04_monitoring.md の 7.3 の 2027-01-01 の行)

## 8. wap001b の移行の記録(2026-12-31)

移行の方法は dhcp001b のとき(7章)と同じ。コマンドと Zabbix・Rundeck 側の変更は生成AIが作り、実機の作業は利用者が行った。

### 8.1 移行の前の読み取り(wap001b。2026-12-31)

- NetworkManager の接続 eth0 は固定で 192.168.100.22/24、ゲートウェイ 192.168.100.1、DNS 192.168.100.18・192.168.100.19(cmdline.txt の ip= の値と同じ)
- 192.168.100.0/24 への送信は eth0(metric 100)が br0(192.168.100.29、metric 425)より優先で、nas001b(192.168.100.7)あては eth0・192.168.100.22 から出る
- サービス用のユーザーで、所属グループの権限でファイルを読むのは zabbix(uid 105、adm)だけ。nas001b の uid 105(zabbix105)は adm に所属済みで、nas001b への追加は不要だった
- カーネル 6.18.65+rpt-rpi-2712 は CONFIG_NFS_FS・CONFIG_NFS_V3・CONFIG_ROOT_NFS・CONFIG_IP_PNP・CONFIG_MACB が y。initramfs(initramfs_2712、MODULES=dep で作られたもの)に scripts/nfs、ipconfig、nfsmount がある。initramfs は作り直していない

### 8.2 行ったこと

| 順 | 場所 | 内容 |
|---|---|---|
| 1 | wap001b | /etc/initramfs-tools/initramfs.conf を MODULES=dep から MODULES=most に変更(コピーは initramfs.conf.bk20261231)。/boot/firmware/cmdline.txt のコピー(cmdline.txt.bk20261231)と、NFS ブート用の cmdline.txt.nfs の作成 |
| 2 | humidai002 | Zabbix のメンテナンス期間 nfs-boot-wap001b(wap001b と backup001、4時間)を API で登録 |
| 3 | backup001、wap001b | backup001、wap001b の順に停止(利用者が root で make_flagfile.sh、touch /var/tmp/stop、stop.sh shutdown を実行)。backup001 の USB ケーブルを USB ハブ側で抜き、wap001b の microSD を nas001b に接続 |
| 4 | nas001b | `mount -o ro /dev/disk/by-partuuid/0d19bb8b-02 /mnt/sd1`、`rsync -aHAXx --numeric-ids /mnt/sd1/ /nfs/wap001/`(97,055 個、4,288,950,580 バイト、終了コード 0)。/etc/exports の /nfs/wap001(192.168.100.22 向け)は変更していない |
| 5 | nas001b | microSD の起動用の領域(0d19bb8b-01)の cmdline.txt を cmdline.txt.nfs の内容に置き換え |
| 6 | wap001b | microSD を戻して起動(19:56)。"/" は 192.168.100.7:/nfs/wap001。hostapd、chrony、nftables、rc-local、zabbix-agent2、nfs-script.mount は active。zabbix ユーザーは /var/log/syslog を読める |
| 7 | backup001 | USB ケーブルを USB ハブに挿して起動(20:01)。/nfs と /nfs/backup のマウント、nfs.mount、rc-local、systemd-timesyncd、zabbix-agent2 は active |

- 移行後の cmdline.txt(1行): `console=serial0,115200 console=tty1 root=/dev/nfs nfsroot=192.168.100.7:/nfs/wap001,rsize=32768,wsize=32768,tcp,vers=3 rw ip=192.168.100.22:192.168.100.7:192.168.100.1:255.255.255.0:wap001:eth0:off:192.168.100.18:192.168.100.19 rootfstype=ext4 fsck.repair=yes rootwait cfg80211.ieee80211_regdom=JP ipv6.disable=1`
- microSD の "/"(0d19bb8b-02)は消していない。cmdline.txt を cmdline.txt.bk20261231 に戻すと、microSD から起動する

### 8.3 Zabbix・Rundeck 側の変更(生成AIの設計)

- ディスク監視: wap001b に macros: *nfs_boot_macros を付けた(/boot/firmware を監視する)
- メンテナンス期間: reboot-sun-1st-0027(nas001b の再起動の時間帯)の対象に wap001b と backup001 を、reboot-sun-1st-0057 の対象に wap001b を加えた。reboot-sat-eom-2357(wap001b の 23:59)は無くした
- 定期再起動: wap001b を、23:59(第2土曜・第4土曜・月末日)から、nas001b の再起動(0:29)のあとの 0:59(翌日)に移した。「再起動_第2・第4土曜の翌日_00:59_ntp001,dns001b,wap001b」「再起動_毎月1日_00:59_ntp001,dns001b,wap001b」の対象に加え、23:59 の3つのジョブは Rundeck から削除した(rundeck_jobs_removed)。理由: nas001b の再起動の間、NFS ブートのサーバーは "/" を読み書きできないため。ほかの NFS ブートのサーバー(1:59〜3:59)とそろえた
- バックアップ: 「バックアップ_毎月1日_01:00_gps001b,wap001b」から wap001b を外し(名前は「バックアップ_毎月1日_01:00_gps001b」)、backup001 上で `backup_file_nfs.sh wap001` を実行する「バックアップ_毎月1日_11:00_wap001b」を加えた。11:00 は、backup001 の root の crontab に残っている行(コメントにした `00 11 1 * * … backup_file_nfs.sh wap001`)の時刻
- ログ監視: dhcp001b の Kea が NFS ブートでの起動直後に記録した DHCP4_BUFFER_RECEIVE_FAIL(Truncated DHCPv4 packet。2026-12-27 13:58 の2行)を、収集の対象から外した(zabbix_log_exclude)。microSD で起動していた 11/10 以降の7回の起動では記録が無く、DHCP の動作には影響しない

## 9. NFS ブートのホストのバックアップに /boot/firmware の config.txt・cmdline.txt を含める(2027-01-01。生成AIの設計)

### 9.1 経緯

- NFS ブートの7台(ntp002、ntp003、ntp004、web001b、web002b、dhcp001b、wap001b)のバックアップは、backup001 上の `backup_file_nfs.sh <名前>` が nas001b の /nfs/<名前> の下から取得する。/nfs/<名前>/boot/firmware の config.txt*・cmdline.txt* も取得の対象
- 各ホストの /boot/firmware の中身は microSD(/dev/mmcblk0p1、vfat)にあり、backup001 からは読めない。NFS 側の /boot/firmware にあるのはコピーで、microSD 側を書き換えても更新されない
- 2026-12-31 に dhcp001b・wap001b で手作業のコピーを行い、前のチャットの生成AIは「microSD 側を書き換えたときはコピーをやり直す」という手作業を残して完了にした。利用者が「対応せずに放置された」「バックアップの処理に不足している分を含められないのか」と指摘した(2027-01-01)

### 9.2 対応

- 7個のバックアップのジョブ(vars/rundeck_jobs.yml)を、対象「<ホスト>,backup001」・step-first・コマンド2つに変えた。1つ目で各ホストが自分の microSD の config.txt*・cmdline.txt* を NFS 側の /boot/firmware にコピーし(`mount --bind / /mnt/nfsroot` → `cp -p` → `umount`。2026-12-31 の手作業と同じ方法)、2つ目で backup001 が backup_file_nfs.sh を実行する。別のジョブは作らず、手作業のコピーは要らない
- 1つ目が失敗しても2つ目は実行する(sequence の keepgoing: true)。その場合ジョブは失敗になり、Zabbix に「Rundeck job failed」が出る
- backup_file_nfs.sh、ジョブの名前、実行日時は変えていない
- Rundeck の資料で確認: strategy に書ける値は node-first と step-first。コマンドのステップの ${node.name} は実行先のノード名になる

### 9.3 結果(2027-01-01 14:39〜14:43 に7個を実行。実行 9928・9933・9938・9943・9948・9953・9958)

- 7個とも succeeded。7台とも、/nfs2/backup/backup_nfs_<名前>_20270101.tar.gz に config.txt・cmdline.txt が入り、microSD 側と NFS 側の sha256 が一致した。/mnt/nfsroot は残っていない
- 「バックアップ_毎月1日_06:30_dhcp001b」の初回実行も、この実行で済んだ
- ntp004 だけ実行ログに1行(cp: /nfs/ntp004/var/spool/cron/crontabs/root を stat できません)。ntp004 に root の crontab のファイルが無いため。06_rundeck.md の 13.3 で対応した
