# shellcheck shell=bash
# Scaffold password hashing, shared by bin/set-principal-password.sh and bin/test-principals.sh.
# Source it; it runs nothing on its own.
#
# THE PLAINTEXT NEVER REACHES THE DATABASE. The key derivation happens here, in python3's
# hashlib.pbkdf2_hmac (standard library), and the SQL these functions produce carries nothing but
# hex. The password is read from standard input, never taken as an argument: argv is visible in
# `ps` and lands in shell history. Feed it with printf, a bash builtin, so it is never on an argv
# either: printf '%s' "${PASSWORD}" | pbkdf2_derive 10000
#
# TWO IMPLEMENTATIONS OF PBKDF2 EXIST: this one, and JWT_SCAFFOLD_CRYPTO in the database. They must
# agree exactly or a password set here cannot be verified at login. pbkdf2_self_test pins this side
# to the published vector that jwt_scaffold_crypto_test pins the other side to; run
# bin/set-principal-password.sh --self-test after changing either.

# Must match jwt_scaffold_crypto.c_default_iterations and c_algorithm.
PBKDF2_DEFAULT_ITERATIONS=10000
PBKDF2_ALGORITHM="PBKDF2-HMAC-SHA256"

# P="password", S="salt", c=1, dkLen=32. The same constant as jwt_scaffold_crypto_test.c_v1_c1,
# and independently confirmed against the database on 2026-08-26 before either implementation
# existed. Agreement with a common external reference is what makes the two sides agree.
PBKDF2_SELF_TEST_VECTOR="120FB6CFFCF8B32C43E7225256C4F837A86548C92CCC35480805987CB70BE17B"

pbkdf2_require_python() {
  command -v python3 >/dev/null 2>&1 || {
    echo "[ERROR] python3 not found on PATH; it derives the key so the plaintext never reaches SQLcl" >&2
    return 1
  }
}

# Prints PASSED or the two values, and returns 0 only if this side matches the published vector.
pbkdf2_self_test() {
  local actual
  actual="$(python3 -c "
import hashlib
print(hashlib.pbkdf2_hmac('sha256', b'password', b'salt', 1, 32).hex().upper())
")"
  if [[ "${actual}" == "${PBKDF2_SELF_TEST_VECTOR}" ]]; then
    echo "[INFO] PBKDF2 self-test PASSED (matches jwt_scaffold_crypto_test.c_v1_c1)"
    return 0
  fi
  echo "[ERROR] PBKDF2 self-test FAILED" >&2
  echo "[ERROR]   expected ${PBKDF2_SELF_TEST_VECTOR}" >&2
  echo "[ERROR]   got      ${actual}" >&2
  return 1
}

# Reads the password from standard input and prints two lines: a fresh 16-byte salt from
# os.urandom, then the 32-byte digest, both uppercase hex. Fails on an empty password or a result
# of the wrong width.
pbkdf2_derive() {
  local iterations="$1" derived salt_hex hash_hex
  if ! [[ "${iterations}" =~ ^[0-9]+$ ]] || [[ "${iterations}" -lt 1000 ]]; then
    echo "[ERROR] iterations must be an integer of at least 1000" >&2
    return 2
  fi
  derived="$(python3 -c "
import hashlib, os, sys
password = sys.stdin.buffer.read()
if not password:
    sys.exit('[ERROR] password must not be empty')
salt = os.urandom(16)
digest = hashlib.pbkdf2_hmac('sha256', password, salt, ${iterations}, 32)
print(salt.hex().upper())
print(digest.hex().upper())
")" || return 1
  salt_hex="$(printf '%s\n' "${derived}" | sed -n '1p')"
  hash_hex="$(printf '%s\n' "${derived}" | sed -n '2p')"
  if [[ ${#salt_hex} -ne 32 || ${#hash_hex} -ne 64 ]]; then
    echo "[ERROR] key derivation produced unexpected widths (salt ${#salt_hex}, hash ${#hash_hex})" >&2
    return 1
  fi
  printf '%s\n%s\n' "${salt_hex}" "${hash_hex}"
}

# Prints the PL/SQL block that stores a derived credential for an existing principal:
#   credential_merge_sql <SUBJECT> <SALT_HEX> <HASH_HEX> <ITERATIONS>
# The subject must already be uppercase. The block resolves the principal by (issuer from the
# schema's JWT profile, subject), updates or inserts JWT_SCAFFOLD_CREDENTIALS, clears the username's lockout
# rows and stamps ROAD_PRINCIPALS.CREDENTIALS_CHANGED_AT, then commits. It carries no INTENT block
# and no WHENEVER line: the caller's script supplies both.
#
# It updates, then inserts if there was no row, rather than using MERGE. Seen on dev on 20 December
# 2026: SQLcl mis-parses a script that sets WHENEVER SQLERROR and holds an anonymous block followed
# by a block containing MERGE with WHEN MATCHED. The FIRST block fails with a WHENEVER usage report
# and is rolled back, whether the script comes on standard input or from a file. Keep the words of
# that statement out of the generated block, comments included.
credential_merge_sql() {
  local subject="$1" salt_hex="$2" hash_hex="$3" iterations="$4"
  if [[ -z "${subject}" || "${subject}" == *"'"* ]]; then
    echo "[ERROR] subject must be non-empty and may not contain a single quote" >&2
    return 2
  fi
  if ! [[ "${salt_hex}" =~ ^[0-9A-F]{32}$ && "${hash_hex}" =~ ^[0-9A-F]{64}$ && "${iterations}" =~ ^[0-9]+$ ]]; then
    echo "[ERROR] credential_merge_sql was given a malformed salt, hash or iteration count" >&2
    return 2
  fi
  cat <<SQL
declare
  l_issuer       varchar2(512 char);
  l_principal_id road_principals.principal_id%type;
  l_profiles     number;
begin
  -- The issuer is read from the JWT profile rather than configured, exactly as 95_data.sql seeds
  -- the bootstrap administrator, so a credential is always attached to the principal that the
  -- currently-registered issuer will actually present.
  select count(*) into l_profiles from user_ords_jwt_profile;
  if l_profiles != 1 then
    raise_application_error(-20001,
      'Expected exactly one ORDS JWT profile, found ' || l_profiles);
  end if;

  select issuer into l_issuer from user_ords_jwt_profile;

  begin
    select principal_id
      into l_principal_id
      from road_principals
     where issuer = l_issuer
       and subject = '${subject}';
  exception
    when no_data_found then
      raise_application_error(-20001,
        'No principal with subject ${subject} for issuer ' || l_issuer
        || ' - create the principal before setting a password');
  end;

  -- Update, then insert if there was no row: bin/password-hash.sh says why this is not one
  -- upsert statement.
  update jwt_scaffold_credentials
     set salt          = hextoraw('${salt_hex}'),
         password_hash = hextoraw('${hash_hex}'),
         iterations    = ${iterations},
         algorithm     = '${PBKDF2_ALGORITHM}'
   where principal_id = l_principal_id;
  if sql%rowcount = 0 then
    insert into jwt_scaffold_credentials (principal_id, salt, password_hash, iterations, algorithm)
    values (l_principal_id, hextoraw('${salt_hex}'), hextoraw('${hash_hex}'),
            ${iterations}, '${PBKDF2_ALGORITHM}');
  end if;

  -- A new password clears any lockout on the username.
  delete from jwt_scaffold_login_failures where username = '${subject}';

  update road_principals
     set credentials_changed_at = systimestamp
   where principal_id = l_principal_id;

  commit;

  dbms_output.put_line('[INFO] Password set for principal ' || l_principal_id
                       || ' (${subject}), ${iterations} iterations');
end;
/
SQL
}
