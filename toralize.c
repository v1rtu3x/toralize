/* toralize.c */

#include "toralize.h"

/*

./toralize <ip> <port>

*/

Req *request(struct sockaddr_in *sock2){
    Req *req;

    req = calloc(1, reqsize);
    if (!req) {
        return NULL;
    }

    req->vn = 4;
    req->cd = 1;
    req->dstport = sock2->sin_port;
    req->dstip = sock2->sin_addr.s_addr;
    strncpy(req->userid, USERNAME, 8);

    return req;

}

static int write_all(int fd, const void *buf, size_t len) {
    const unsigned char *p = buf;
    size_t written = 0;

    while (written < len) {
        ssize_t n = write(fd, p + written, len - written);
        if (n <= 0) {
            return -1;
        }
        written += (size_t)n;
    }
    return 0;
}

static int read_all(int fd, void *buf, size_t len) {
    unsigned char *p = buf;
    size_t received = 0;

    while (received < len) {
        ssize_t n = read(fd, p + received, len - received);
        if (n <= 0) {
            return -1;
        }
        received += (size_t)n;
    }
    return 0;
}


int connect(int s2, const struct sockaddr *sock2,
        socklen_t addrlen){

    int s;
    struct sockaddr_in sock;
    Req *req;
    Res *res;
    char buf[ressize];
    int success;
    char tmp[512];
    int (*p)(int, const struct sockaddr*, socklen_t);

    p = dlsym(RTLD_NEXT, "connect");
    s = socket(AF_INET, SOCK_STREAM, 0);
    if (s < 0){
        perror("socket");
        return -1;
    }

    sock.sin_family = AF_INET;
    sock.sin_port = htons(PROXYPORT);
    sock.sin_addr.s_addr = inet_addr(PROXY);

    if (p(s, (struct sockaddr*)&sock, sizeof(sock))){
        perror("connect");
        close(s);
        return -1;
    }
    printf("Connected to the proxy\n");
    req = request((struct sockaddr_in*)sock2);
    if (!req || write_all(s, req, reqsize) < 0){
        perror("write");
        free(req);
        close(s);
        return -1;
    }

    memset(buf, 0, ressize);
    if (read_all(s, buf, ressize) < 0){
        fprintf(stderr, "Proxy closed before a complete SOCKS4 response\n");
        errno = ECONNRESET;
        free(req);
        close(s);

        return -1;
    }

    res = (Res*)buf;
    success = (res->cd == 90);
    if(!success){
        fprintf(stderr, "Unable to traverse the proxy,"
            "error code: %d\n", res->cd);
        errno = ECONNREFUSED;

        close(s);
        free(req);

        return -1;
    }

    printf("Successfully connected through the proxy\n ");

    if (dup2(s, s2) < 0) {
        perror("dup2");
        close(s);
        free(req);
        return -1;
    }
    close(s);
    free(req);

    return 0;
}
