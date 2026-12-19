# 定義変更の固定手順

Zabbix の設定・監視定義を変更するときは、必ず次の手順で行う。Zabbix のフロントエンドで直接変更しない(次回の playbook 実行で定義の内容に戻るため)。

- 実行端末: humidai002(ユーザー pi)
- 作業ディレクトリ: ~/zabbix-ansible(正本)

## 1. 手順

2026-12-13 から、main に直接コミットせず、作業ごとにブランチを作る(利用者の指摘を受けた変更。手順の形は生成AIの設計)。

| 順 | 作業 | 内容 |
|---|---|---|
| 1 | 現在地の確認 | `pwd`。/home/pi/zabbix-ansible 以外なら `cd ~/zabbix-ansible` |
| 2 | ブランチの作成 | 今いるブランチが main で、コミット待ちのファイルが無く、main の先頭が想定のコミットのときだけ `git switch -c <ブランチ名>` |
| 3 | 定義の修正 | 差分ファイルを /tmp に作り、sha256 が一致するときだけ `git apply` で適用する |
| 4 | commit | ファイルを指定して `git commit -m "<ロール名>: <変更内容>" -- <ファイル>`(`git add .` と、ファイルを指定しない commit は使わない) |
| 5 | ブランチの push | `git push -u origin <ブランチ名>` |
| 6 | 構文の確認と実行(1回目) | `ansible-playbook <playbook> --syntax-check` のあと `ansible-playbook <playbook>`。実機への反映は、main へのマージの前に、ブランチの状態で行う |
| 7 | 再実行とマージ | ブランチの中身(`git rev-parse HEAD^{tree}`)が作成した内容と一致し、再実行が changed=0・失敗なしのときだけ、`git switch main` → `git merge --no-ff <ブランチ名>` → `git push origin main` → ブランチを手元と GitHub の両方から削除 |
| 8 | 後始末 | /tmp に作ったファイルを `rm -v` で削除し、`git --no-pager log --oneline --graph -3` と `git status -sb` で状態を表示する |
| 9 | 結果の確認 | Zabbix API で確認(03_api_check.md) |

- 手順7で changed=0 にならない場合はマージしない。main は変わらないので、原因を直してブランチに commit を足す
- 設計書・コメントだけの変更では、手順6・7の実行を構文の確認に置き換える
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
