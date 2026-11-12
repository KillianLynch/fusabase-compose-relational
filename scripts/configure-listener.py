import os
from pathlib import Path
home = Path(os.environ['ORACLE_HOME']) / 'network/admin'
tls = os.environ['BROWN_TLS_PATH']
p = home / 'listener.ora'
s = p.read_text()
needle = '(ADDRESS = (PROTOCOL = TCP)(HOST = 0.0.0.0)(PORT = 1521))'
if '(PORT = 2484)' not in s:
    if needle not in s:
        raise RuntimeError('Unexpected listener template; refusing an unverified rewrite')
    s = s.replace(needle, needle + '\n      (ADDRESS = (PROTOCOL = TCPS)(HOST = 0.0.0.0)(PORT = 2484))')
if 'WALLET_LOCATION' not in s:
    s += '\nWALLET_LOCATION=(SOURCE=(METHOD=FILE)(METHOD_DATA=(DIRECTORY=' + tls + ')))\nTLS_CLIENT_AUTHENTICATION=FALSE\n'
p.write_text(s)
p = home / 'sqlnet.ora'
s = p.read_text()
if 'TLS_CLIENT_AUTHENTICATION' not in s:
    s += '\nTLS_CLIENT_AUTHENTICATION=FALSE\n'
p.write_text(s)
