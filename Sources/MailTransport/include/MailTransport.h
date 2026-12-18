#pragma once
#include <stddef.h>
int volley_submit(int gmail, const char *user, const char *password, const char *to,
                  const unsigned char *bytes, size_t length);
