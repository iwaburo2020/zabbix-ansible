#!/bin/bash
# 定義変更の固定手順をまとめて実行する。使い方と変更ファイルの形は docs/runbook/01_ansible_workflow.md の 1章。
#   scripts/chg.sh apply <ブランチ名> <sha256> | finish <ブランチ名> | abort <ブランチ名> | pack <ブランチ名> [-0] [playbook ...]
set -u -o pipefail

FILTER='^(changed|fatal|failed)|FAILED|"msg":|PLAY RECAP|changed='

stop() { echo "STOP_$1: $2"; exit 1; }

hdr() { sed -n "s/^#chg $1=//p" "$CHG" | head -n 1; }

check_name() {
  [[ "$1" =~ ^[a-z0-9][a-z0-9._-]*$ && "$1" != main ]] || stop name "ブランチ名が使えない形です: $1"
}

run_playbook() { # $1=playbook(引数付き) $2=回数
  local log="/tmp/$B.$(echo "$1" | tr -c 'A-Za-z0-9._\n' '_').$2.log" rc
  echo "== ansible-playbook $1 ($2回目) =="
  ansible-playbook $1 2>&1 | tee "$log" | grep -E "$FILTER"
  rc=${PIPESTATUS[0]}
  [ "$rc" -eq 0 ] || { git config "branch.$B.chgstate" ng; stop playbook "$1 の$2回目が失敗しました(終了コード $rc)。ログ: $log"; }
  if [ "$2" -eq 2 ]; then
    awk '/^PLAY RECAP/{r=1;next} r&&/ok=/{n++; if($0!~/changed=0 /||$0!~/unreachable=0 /||$0!~/failed=0 /)b++} END{exit !(n>0&&b==0)}' "$log" \
      || { git config "branch.$B.chgstate" ng; stop second_run "$1 の2回目に changed・unreachable・failed が 0 でない行があります。ログ: $log"; }
    echo "OK_second_run: $1 は2回目 changed=0・unreachable=0・failed=0"
  fi
}

cmd_apply() {
  [ $# -eq 2 ] || stop usage "scripts/chg.sh apply <ブランチ名> <sha256>"
  B=$1; check_name "$B"
  local now; now=$(date +%u%H%M)
  [[ "$now" < 62330 || "$now" > 70005 ]] || stop reboot_window "土曜 23:30〜日曜 0:05 は開始しません(humidai002 の定期再起動 土曜 23:59)"
  CHG=/tmp/$B.chg
  ls /tmp/"$B".b64.* >/dev/null 2>&1 || stop no_parts "/tmp/$B.b64.<番号> がありません"
  cat $(ls -v /tmp/"$B".b64.*) | base64 -d 2>/dev/null | gunzip > "$CHG" 2>/dev/null \
    || stop decode "貼り付けた文字列を元に戻せません(途中で切れています)。変更は何も行っていません"
  echo "$2  $CHG" | sha256sum -c --status - 2>/dev/null || stop sha256 "sha256 が一致しません。変更は何も行っていません"
  local base tree msg merge pbs zero cur orig created=0 pb
  base=$(hdr base); tree=$(hdr tree); msg=$(hdr message); merge=$(hdr merge); pbs=$(hdr playbooks); zero=$(hdr zero)
  [ -n "$base" ] && [ -n "$tree" ] && [ -n "$msg" ] || stop header "変更ファイルの先頭の行(base、tree、message)が足りません"
  cur=$(git branch --show-current); orig=$(git rev-parse HEAD)
  [ -z "$(git status --porcelain)" ] || stop dirty "コミットしていない変更があります。変更は何も行っていません"
  [[ "$orig" == "$base"* ]] || stop base "先頭が想定($base)と違います(今は $(git rev-parse --short HEAD))。変更は何も行っていません"
  [ "$cur" = main ] || [ "$cur" = "$B" ] || stop branch "今いるブランチ($cur)が main でも $B でもありません。変更は何も行っていません"
  sed '/^#chg /d' "$CHG" | git apply --check --index ${zero:+--unidiff-zero} - || stop apply "差分を適用できません。変更は何も行っていません"
  if [ "$cur" = main ]; then git switch -q -c "$B" || stop branch "ブランチ $B を作れません"; created=1; fi
  rollback() {
    git reset -q --hard "$orig"
    [ "$created" -eq 1 ] && git switch -q main && git branch -q -D "$B"
    stop "$1" "$2。適用前の状態に戻しました"
  }
  sed '/^#chg /d' "$CHG" | git apply --index ${zero:+--unidiff-zero} - || rollback apply "差分を適用できません"
  while IFS= read -r pb; do
    [ -n "$pb" ] || continue
    ansible-playbook ${pb%% *} --syntax-check >/dev/null 2>"/tmp/$B.syntax.log" || { cat "/tmp/$B.syntax.log"; rollback syntax "${pb%% *} の構文の検査が失敗しました"; }
    echo "OK_syntax: ${pb%% *}"
  done < <(echo "$pbs" | tr ';' '\n' | sed 's/^ *//;s/ *$//')
  git commit -q -m "$msg" || rollback commit "コミットできません"
  [ "$(git rev-parse 'HEAD^{tree}')" = "$tree" ] || rollback tree "コミットの中身が想定($tree)と違います"
  echo "OK_commit: $(git rev-parse --short HEAD) tree=$tree"
  git --no-pager show --stat --format='%s' HEAD
  [ -z "$merge" ] || git config "branch.$B.description" "$merge"
  git config "branch.$B.chgstate" ng
  git push -q -u origin "$B" || stop push "ブランチ $B を GitHub に送れません(コミットは手元にあります)"
  echo "OK_push: origin/$B"
  while IFS= read -r pb; do
    [ -n "$pb" ] || continue
    run_playbook "$pb" 1
    run_playbook "$pb" 2
  done < <(echo "$pbs" | tr ';' '\n' | sed 's/^ *//;s/ *$//')
  git config "branch.$B.chgstate" ok
  echo "OK_apply_done: ブランチ $B $(git rev-parse --short HEAD)。main は変えていません"
}

cmd_finish() {
  [ $# -eq 1 ] || stop usage "scripts/chg.sh finish <ブランチ名>"
  B=$1; check_name "$B"
  local msg
  [ "$(git branch --show-current)" = "$B" ] || stop branch "今いるブランチが $B ではありません。変更は何も行っていません"
  [ -z "$(git status --porcelain)" ] || stop dirty "コミットしていない変更があります。変更は何も行っていません"
  [ "$(git config "branch.$B.chgstate")" = ok ] || stop not_ok "apply が最後まで成功していません。マージしません"
  [ "$(git rev-parse HEAD)" = "$(git rev-parse "origin/$B" 2>/dev/null)" ] || stop not_pushed "GitHub のブランチと手元が違います。マージしません"
  msg=$(git config "branch.$B.description"); [ -n "$msg" ] || msg=$(git log --reverse --format=%s "main..$B" | head -n 1)
  git switch -q main && git merge -q --no-ff -m "Merge branch '$B': $msg" "$B" && git push -q origin main || stop not_merged "main へのマージまたは送信ができません"
  echo "OK_merged: main $(git rev-parse --short HEAD)"
  git branch -q -d "$B" && git push -q origin --delete "$B" || stop branch_delete "ブランチ $B を削除できません(マージは済んでいます)"
  echo "OK_branch_deleted: $B"
  rm -v /tmp/"$B".* 2>/dev/null
  git status -sb
  echo "OK_finish_done: main $(git rev-parse --short HEAD)"
}

cmd_abort() {
  [ $# -eq 1 ] || stop usage "scripts/chg.sh abort <ブランチ名>"
  B=$1; check_name "$B"
  [ -z "$(git status --porcelain)" ] || stop dirty "コミットしていない変更があります。変更は何も行っていません"
  git switch -q main || stop branch "main に切り替えられません"
  if git show-ref --verify --quiet "refs/heads/$B"; then git branch -q -D "$B"; fi
  if git ls-remote --exit-code --heads origin "$B" >/dev/null 2>&1; then git push -q origin --delete "$B"; fi
  rm -v /tmp/"$B".* 2>/dev/null
  git status -sb
  echo "OK_abort_done: ブランチ $B を捨てました。main $(git rev-parse --short HEAD) は変えていません"
}

cmd_pack() {
  [ $# -ge 1 ] || stop usage "scripts/chg.sh pack <ブランチ名> [-0] [playbook ...]"
  B=$1; shift; check_name "$B"
  local zero="" u=3 out pbs i=0 f
  if [ "${1:-}" = "-0" ]; then zero=1; u=0; shift; fi
  pbs=$(IFS=';'; echo "$*")
  out=${CHG_OUT:-/tmp}
  [ "$(git rev-list --count "$B^..$B")" -eq 1 ] || stop pack "$B の先頭がマージコミットです"
  {
    echo "#chg base=$(git rev-parse --short "$B^")"
    echo "#chg tree=$(git rev-parse "$B^{tree}")"
    echo "#chg message=$(git log -1 --format=%s "$B")"
    [ -z "${CHG_MERGE:-}" ] || echo "#chg merge=$CHG_MERGE"
    [ -z "$pbs" ] || echo "#chg playbooks=$pbs"
    [ -z "$zero" ] || echo "#chg zero=1"
    git diff --binary -U$u "$B^" "$B"
  } > "$out/$B.chg"
  rm -f "$out/$B".b64.*
  gzip -9n -c "$out/$B.chg" | base64 -w0 | split -b "${CHG_SPLIT:-1850}" -d -a 2 - "$out/$B.part."
  for f in "$out/$B".part.*; do i=$((i+1)); mv "$f" "$out/$B.b64.$i"; done
  echo "parts=$i sha256=$(sha256sum "$out/$B.chg" | cut -d' ' -f1)"
}

main() {
  cd "$(dirname "$(readlink -f "$0")")/.." || exit 1
  local c=${1:-}; [ $# -gt 0 ] && shift
  case "$c" in
    apply) cmd_apply "$@" ;;
    finish) cmd_finish "$@" ;;
    abort) cmd_abort "$@" ;;
    pack) cmd_pack "$@" ;;
    *) stop usage "scripts/chg.sh apply|finish|abort|pack ..." ;;
  esac
}
main "$@"; exit
