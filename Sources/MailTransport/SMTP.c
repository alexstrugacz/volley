#include "MailTransport.h"
#include <curl/curl.h>
#include <string.h>
#include <pthread.h>

struct message { const unsigned char *ptr; size_t left; };

static size_t read_message(char *buffer, size_t size, size_t count, void *context) {
    struct message *m = context;
    size_t n = size * count;
    if (n > m->left) n = m->left;
    memcpy(buffer, m->ptr, n);
    m->left -= n;
    m->ptr += n;
    return n;
}

static pthread_once_t once = PTHREAD_ONCE_INIT;
static void setup(void) { curl_global_init(CURL_GLOBAL_DEFAULT); }

int volley_submit(int gmail, const char *user, const char *password, const char *to,
                  const unsigned char *bytes, size_t length) {
    pthread_once(&once, setup);
    CURL *curl = curl_easy_init();
    if (!curl) return -1;
    struct curl_slist *recipients = curl_slist_append(NULL, to);
    struct message mail = { bytes, length };
    CURLcode code = CURLE_OUT_OF_MEMORY;
    if (!recipients) goto end;
    #define SET(option, value) if ((code = curl_easy_setopt(curl, option, value)) != CURLE_OK) goto end
    SET(CURLOPT_URL, gmail ? "smtp://smtp.gmail.com:587" : "smtp://smtp.mail.me.com:587");
    SET(CURLOPT_USE_SSL, (long)CURLUSESSL_ALL);
    SET(CURLOPT_USERNAME, user);
    SET(CURLOPT_PASSWORD, password);
    SET(CURLOPT_MAIL_FROM, user);
    SET(CURLOPT_MAIL_RCPT, recipients);
    SET(CURLOPT_READFUNCTION, read_message);
    SET(CURLOPT_READDATA, &mail);
    SET(CURLOPT_INFILESIZE_LARGE, (curl_off_t)length);
    SET(CURLOPT_UPLOAD, 1L);
    SET(CURLOPT_NOSIGNAL, 1L);
    SET(CURLOPT_CONNECTTIMEOUT, 15L);
    SET(CURLOPT_TIMEOUT, 60L);
    code = curl_easy_perform(curl);
end:
    curl_slist_free_all(recipients);
    curl_easy_cleanup(curl);
    return (int)code;
}
