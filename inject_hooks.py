import sys
import re

def inject_regex_c90(source_file, target_function, injection_code):
    with open(source_file, 'r') as f:
        source_code = f.read()
    
    # Matches the function signature and opening brace
    # Greedily matches lines that look like standard C90 declarations ending in a semicolon
    pattern = re.compile(
        r'(?P<func_sig>\b' + re.escape(target_function) + r'\s*\([^)]*\)\s*\{)'
        r'(?P<decls>(\s*(?:(?:unsigned|signed|static|volatile|const|register|struct|union|enum)\s+)*(?:int|char|short|long|float|double|void|\w+_t)\s+(?:\*?\s*\w+(?:\[[^\]]*\])?(?:[^;]*))?;\s*)*)',
        re.MULTILINE
    )
    
    replacement = rf'\g<func_sig>\g<decls>\n    {injection_code}\n'
    new_source = pattern.sub(replacement, source_code)
    
    with open(source_file, 'w') as f:
        f.write(new_source)

if __name__ == "__main__":
    if len(sys.argv) < 4:
        print("Usage: python3 inject_hooks.py <file.c> <function> <code_to_inject>")
        sys.exit(1)
    
    source_file = sys.argv[1]
    target_function = sys.argv[2]
    injection_code = sys.argv[3]
    
    print(f"[*] Injecting hook into {target_function} in {source_file}...")
    inject_regex_c90(source_file, target_function, injection_code)
    print("[+] Done.")
