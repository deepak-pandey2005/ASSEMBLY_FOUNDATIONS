/* Side-by-side C reference for Project 08: JSON Lexer & Key Extractor */
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

static const char *json_find_key(const char *json, const char *key) {
    size_t klen = strlen(key);
    const char *p = json;
    while ((p = strchr(p, '"')) != NULL) {
        if (strncmp(p + 1, key, klen) == 0 && p[1 + klen] == '"') {
            p += klen + 2;
            while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r' || *p == ':') p++;
            return p;
        }
        p++;
    }
    return NULL;
}

static void extract_str(const char *val, char *out, size_t max_len) {
    if (!val || *val != '"') { out[0] = 0; return; }
    val++;
    size_t i = 0;
    while (i < max_len && val[i] && val[i] != '"') { out[i] = val[i]; i++; }
    out[i] = 0;
}

int main(void) {
    static char buf[65537];
    size_t len = 0;
    ssize_t n;
    while (len < 65536 && (n = read(0, buf + len, 65536 - len)) > 0) len += (size_t)n;
    const char *doc = len ? (buf[len] = 0, buf)
                          : "{ \"name\": \"Assembly Foundations\", \"version\": 2026, \"active\": true, \"author\": \"deepak\" }";

    char val[256];
    const char *v;
    if ((v = json_find_key(doc, "name")))    { extract_str(v, val, 255); printf("[+] Found key 'name'    => '%s'\n", val); }
    if ((v = json_find_key(doc, "version"))) {
        int64_t num = 0;
        while (*v >= '0' && *v <= '9') { num = num * 10 + (*v - '0'); v++; }
        printf("[+] Found key 'version' => %ld\n", num);
    }
    if ((v = json_find_key(doc, "author")))  { extract_str(v, val, 255); printf("[+] Found key 'author'  => '%s'\n", val); }
    if ((v = json_find_key(doc, "active")))  {
        printf("[+] Found key 'active'  => ");
        while (*v && *v != ' ' && *v != ',' && *v != '}' && *v != '\n') putchar(*v++);
        putchar('\n');
    }
    return 0;
}
