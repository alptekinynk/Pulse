int launch(int *master,const char *host,const char *user,const char *port,const char *home,const char *helper,const char *endpoint);
int listenPassword(const char *endpoint);
int passwordClient(int listener,int ssh);
int askPassword(const char *prompt);
void resizeShell(int fd,int cols,int rows);
int echoOff(int fd);
