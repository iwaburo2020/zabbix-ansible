# 定義変更の固定手順

Zabbix の設定・監視定義を変更するときは、必ず次の手順で行う。Zabbix のフロントエンドで直接変更しない(次回の playbook 実行で定義の内容に戻るため)。

- 実行端末: humidai002(ユーザー pi)
- 作業ディレクトリ: ~/zabbix-ansible(正本)

## 1. 手順

2026-12-13 から、main に直接コミットせず、作業ごとにブランチを作る(利用者の指摘を受けた変更。手順の形は生成AIの設計)。
2026-12-27 から、毎回同じ部分を scripts/chg.sh にまとめた(利用者の 2026-12-20 の指摘「手順が固定化・自動化されていない」を受けた変更)。

| 順 | 作業 | 内容 |
|---|---|---|
| 1 | 現在地の確認 | `pwd`。/home/pi/zabbix-ansible 以外なら `cd ~/zabbix-ansible` |
| 2 | 変更ファイルの配置 | 生成AIが示す文字列(変更ファイルを gzip + base64 にして 1,850 文字ごとに分けたもの)を、`printf '%s' '<文字列>' > /tmp/<ブランチ名>.b64.<番号>` で置く |
| 3 | 適用から実行まで | `scripts/chg.sh apply <ブランチ名> <sha256>`(1.1) |
| 4 | 照合 | 3 の表示を生成AIが照合する |
| 5 | 結果の記録(ある場合) | 設計書への記録は、同じブランチに 2〜4 をもう一度行ってコミットを足す(マージを1回にするため) |
| 6 | マージと後始末 | `scripts/chg.sh finish <ブランチ名>`(1.2) |
| 7 | 結果の確認 | Zabbix API で確認(03_api_check.md) |

### 1.1 scripts/chg.sh apply が行うこと

上から順に行い、どれかが満たされないと `STOP_<理由>` を表示して止まる。コミットの前に止まった場合は、適用前の状態に戻す。

1. 土曜 23:30〜日曜 0:05(humidai002 の定期再起動 土曜 23:59)なら開始しない
2. /tmp/<ブランチ名>.b64.<番号> をつないで元に戻し、sha256 が引数と一致することを確かめる
3. コミット待ちのファイルが無く、先頭が変更ファイルの想定(base)と同じことを確かめる。今いるブランチが main ならブランチを作り、<ブランチ名> ならそのブランチにコミットを足す
4. 差分を適用する
5. 変更ファイルに書かれた playbook の構文を検査する(`ansible-playbook <playbook> --syntax-check`)
6. コミットし、中身(`git rev-parse HEAD^{tree}`)が変更ファイルの想定(tree)と同じことを確かめる
7. ブランチを GitHub に送る
8. playbook を2回ずつ実行する(実機への反映は、main へのマージの前に、ブランチの状態で行う)。画面には変更・失敗・結果の行だけを出し、全部の表示は /tmp/<ブランチ名>.<playbook>.<回>.log に残す
9. 2回目の結果の全部の行が changed=0・unreachable=0・failed=0 のときだけ `OK_apply_done` を表示する(2回目に変更が出るなら playbook の誤り。1.2 のマージはできない)

- 8・9 で止まった場合、main は変わらない。原因を直す変更ファイルで、同じブランチにもう一度 apply する
- playbook の無い変更(設計書・コメントだけ)では、5・8・9 は行われない

### 1.2 scripts/chg.sh finish が行うこと

今いるブランチが <ブランチ名> で、コミット待ちが無く、apply が最後まで成功していて、GitHub のブランチと手元が同じときだけ、次を行う。

1. `git switch main` → `git merge --no-ff` → `git push origin main`
2. ブランチを手元と GitHub の両方から削除する
3. /tmp/<ブランチ名>.* を `rm -v` で削除する
4. `git status -sb` を表示する

### 1.3 そのほか

- マージせずに捨てるとき: `scripts/chg.sh abort <ブランチ名>`(main に戻り、ブランチを手元と GitHub から削除し、/tmp/<ブランチ名>.* を削除する)
- 変更ファイルを作るとき(作成側): 変更をコミットしたブランチで `CHG_MERGE="<マージの説明>" scripts/chg.sh pack <ブランチ名> [-0] [playbook ...]`。/tmp に <ブランチ名>.chg と <ブランチ名>.b64.<番号> ができ、片数と sha256 が表示される。`-0` は前後の行を省いた差分にする(設計書の差分の片数を減らすとき)。引数付きの playbook は `"zabbix_agent.yml -l <ホスト名>"` のように1つの引数で書く
- 変更ファイルの形: 先頭に `#chg base=`・`#chg tree=`・`#chg message=`・`#chg merge=`・`#chg playbooks=`(`;` 区切り)・`#chg zero=1` の行、続けて git の差分
- 実行時に入力を求める playbook(2.2)は、表示を絞り込むため apply では実行できない。構文の検査だけにして、playbook は手で実行する
- 2026-12-26 までの形との違い: 構文の検査をコミットの前に移した。作業終了時の `git --no-pager log --oneline --graph -3` をやめた(生成AIが GitHub を読んで照合する)。`git status -sb` は残した
- 差分の表示を手順に入れるときは、途中で止まらない形にする(`git --no-pager …`、`--stat`)

## 2. 実行時の入力

### 2.1 BECOME password

入力は不要(BECOME password: は表示されない)。2026-11-23 に変更した。

| 対象ホスト | sudo のパスワード |
|---|---|
| raspberrypi-desktop(ユーザー ubuntu) | host_vars/raspberrypi-desktop.yml の `ansible_become_password` で、humidai002 の `~/.ansible_become_raspberrypi-desktop`(権限 600)から読み込む |
| 上記以外(Raspberry Pi OS、AlmaLinux) | 不要(sudo にパスワードが不要) |
| Windows、Zabbix API を使う playbook | sudo を使わない |

- ansible.cfg は `become_ask_pass = false`
- `~/.ansible_become_raspberrypi-desktop` が無いと、raspberrypi-desktop を対象にする playbook・コマンドはエラーで止まる
- ubuntu の sudo パスワードを変えたときは、このファイルも同じ値に書き換える

### 2.2 playbook が求めるパスワード

| playbook | プロンプト | 入力する内容 |
|---|---|---|
| zabbix_db.yml | Zabbix DBユーザーのパスワード(シングルクォート不可) | 設定する Zabbix DB ユーザーのパスワード(確認のため2回) |
| zabbix_server.yml | Zabbix DBユーザーのパスワード(zabbix_db.yml で設定したもの) | zabbix_db.yml で設定したパスワード |

## 3. 実行順(全体を構築し直す場合)

| 順 | playbook | 前提 |
|---|---|---|
| 1 | zabbix_db.yml | - |
| 2 | zabbix_server.yml | zabbix_db.yml 実行済み |
| 3 | sudoers_pi.yml | pi の sudo 設定がほかのホストと異なるホストがある場合のみ |
| 4 | zabbix_agent.yml、zabbix_agent_almalinux.yml、zabbix_agent_windows.yml | - |
| 5 | zabbix_nfs.yml、zabbix_nat.yml、zabbix_route.yml | - |
| 6 | zabbix_groups.yml | Zabbix サーバー構築済み |
| 7 | zabbix_templates.yml | zabbix_groups.yml 実行済み(テンプレートグループ Templates/Custom) |
| 8 | zabbix_hosts.yml | zabbix_groups.yml、zabbix_templates.yml 実行済み |
| 9 | zabbix_maintenance.yml | zabbix_hosts.yml 実行済み |
| 10 | zabbix_dashboard.yml | zabbix_templates.yml、zabbix_hosts.yml 実行済み |
| 11 | zabbix_mail.yml | humidai002 に ~/.zabbix_mail_from、~/.zabbix_mail_password、~/.zabbix_mail_to を作成済み |

## 4. 定義を書くときの注意

- OS 標準の設定ファイルは変更・削除しない(Zabbix のダッシュボード等のアプリ側の設定はこの対象外)
- ホストごとに実行を分けず、ほかのサーバーの設定に合わせる
- ansible-core 2.19 では、loop するタスクの name に item を使うと警告が出るため使わない(表示は loop_control の label で行う)
- zabbix_host の link_templates には、そのホストにリンクするテンプレートをすべて列挙する(列挙しなかったテンプレートはリンク解除される)
- 独自テンプレートに標準テンプレートをリンクしない(理由は docs/design/03_groups_templates.md)
- API トークン・SNMP コミュニティー名・パスワードの値はリポジトリに書かない(保存場所は README.md)
