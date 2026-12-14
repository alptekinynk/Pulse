#include <util.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdlib.h>
#include <termios.h>
#include <sys/ioctl.h>
#include <signal.h>
#include "shell.h"
int launch(int *master,const char *host,const char *user,const char *port,const char *home){
    struct winsize size={24,80,0,0};
    int pid=forkpty(master,NULL,NULL,&size);
    if(pid==0){
        signal(SIGPIPE,SIG_DFL);
        chdir(home);
        if(*host) execl("/usr/bin/ssh","ssh","-o","ForwardAgent=no","-o","StrictHostKeyChecking=ask","-o","ServerAliveInterval=30","-p",port,"-l",user,"--",host,NULL);
        else execl("/bin/zsh","-zsh",NULL);
        _exit(127);
    }
    if(pid>0) fcntl(*master,F_SETFD,FD_CLOEXEC);
    return pid;
}
void resizeShell(int fd,int cols,int rows){
    struct winsize size={rows,cols,0,0};
    ioctl(fd,TIOCSWINSZ,&size);
}
int echoOff(int fd){
    struct termios t;
    return tcgetattr(fd,&t)==0 && !(t.c_lflag&ECHO) && (t.c_lflag&ICANON);
}
