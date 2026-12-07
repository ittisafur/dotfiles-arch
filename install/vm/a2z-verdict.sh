#!/bin/sh
# Sourced by test-a2z.sh (and tested by install/tests/vmrig.sh): the remote push-guard probe and the PASS/FAIL rule.

# Run on the guest. Prints the names of anything that could push. `[b]ak push` cannot match the shell that carries
# this very command line (that text contains the literal "[b]ak push", which the regex [b]ak push does not match).
A2Z_PUSH_CHECK='for u in bak-push.timer bak-shutdown-push.service; do systemctl --user is-enabled --quiet "$u" 2>/dev/null && printf "%s " "$u"; done; pgrep -f "[b]ak(-sh)? push" >/dev/null 2>&1 && printf "bak-push-running"; true'

# a2z_verdict: needs T1 T1MAX T2 TEST_RC PAR_RC PUSH ST (guest-status.sh output); optional A2Z_ALLOW_FAILED (default empty).
# Sets VERDICT=PASS|FAIL and WHY. PASS needs: tier 1 in time, tier2 done, NO failed= module (except the allow list),
# no failed/stuck adopt, test.sh rc 0, parity rc 0, and no way for the VM to push.
a2z_verdict() {
  VERDICT=PASS; WHY=''
  [ -n "${T1:-}" ] && [ "$T1" -le "$T1MAX" ] 2>/dev/null || { VERDICT=FAIL; WHY="$WHY tier1(${T1:-unknown}s>${T1MAX}s);"; }
  [ "$T2" = done ] || { VERDICT=FAIL; WHY="$WHY tier2=$T2;"; }
  _f=$(printf '%s\n' "${ST:-}" | sed -n 's/^tier2_failed=//p'); _af=$(printf '%s\n' "${ST:-}" | sed -n 's/^adopt_failed=//p'); _as=$(printf '%s\n' "${ST:-}" | sed -n 's/^adopt_stuck=//p')
  _bad=''; for _m in $_f; do case " ${A2Z_ALLOW_FAILED:-} " in *" $_m "*) ;; *) _bad="$_bad $_m" ;; esac; done
  [ -z "$_bad" ] || { VERDICT=FAIL; WHY="$WHY failed modules:$_bad;"; }
  [ -z "$_af$_as" ] || { VERDICT=FAIL; WHY="$WHY adopt failed=[$_af] stuck=[$_as];"; }
  [ "${TEST_RC:-1}" = 0 ] || { VERDICT=FAIL; WHY="$WHY test.sh rc=${TEST_RC:-?};"; }
  [ "${PAR_RC:-1}" = 0 ] || { VERDICT=FAIL; WHY="$WHY parity rc=${PAR_RC:-?};"; }
  [ -z "${PUSH:-}" ] || { VERDICT=FAIL; WHY="$WHY push-guard($PUSH);"; }
}
