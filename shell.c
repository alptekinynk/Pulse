#include <util.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdlib.h>
#include <termios.h>
#include <sys/ioctl.h>
#include <signal.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <libproc.h>
#include <readpassphrase.h>
#include <stdio.h>
#include <string.h>
#include "shell.h"

static int channel(const char *path,int server){
    struct sockaddr_un addr={.sun_family=AF_UNIX};
    if(strlcpy(addr.sun_path,path,sizeof addr.sun_path)>=sizeof addr.sun_path)return -1;
    int fd=socket(AF_UNIX,SOCK_STREAM,0);
    if(fd<0)return -1;
    fcntl(fd,F_SETFD,FD_CLOEXEC);
    if(server){
        if(bind(fd,(struct sockaddr *)&addr,sizeof addr)==0 && listen(fd,4)==0){
            fcntl(fd,F_SETFL,O_NONBLOCK);
            return fd;
        }
    }else if(connect(fd,(struct sockaddr *)&addr,sizeof addr)==0)return fd;
    close(fd);
    return -1;
}
int listenPassword(const char *endpoint){return channel(endpoint,1);}

// Only a helper spawned directly by this session's ssh may request its password.
int passwordClient(int listener,int ssh){
    int fd=accept(listener,NULL,NULL);
    if(fd<0)return -1;
    pid_t pid=0;
    socklen_t len=sizeof pid;
    struct proc_bsdinfo info;
    char remote[PROC_PIDPATHINFO_MAXSIZE],local[PROC_PIDPATHINFO_MAXSIZE];
    if(getsockopt(fd,SOL_LOCAL,LOCAL_PEERPID,&pid,&len)==0 &&
       proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&info,sizeof info)==sizeof info &&
       info.pbi_ppid==ssh && proc_pidpath(pid,remote,sizeof remote)>0 &&
       proc_pidpath(getpid(),local,sizeof local)>0 && !strcmp(remote,local)){
        int on=1;
        setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&on,sizeof on);
        fcntl(fd,F_SETFD,FD_CLOEXEC);
        return fd;
    }
    close(fd);
    return -1;
}
int askPassword(const char *prompt){
    const char *endpoint=getenv("PULSE_ENDPOINT"),*target=getenv("PULSE_TARGET");
    if(!endpoint || !target)return 1;
    char expected[512],interactive[512],buf[4096];
    snprintf(expected,sizeof expected,"%s's password:",target);
    snprintf(interactive,sizeof interactive,"(%s) Password:",target);
    size_t n=strlen(prompt);
    while(n && prompt[n-1]==' ')n--;
    const char *hint=getenv("SSH_ASKPASS_PROMPT");
    if(!hint &&
       ((n==strlen(expected) && !strncasecmp(prompt,expected,n)) ||
        (n==strlen(interactive) && !strncasecmp(prompt,interactive,n)))){
        int fd=channel(endpoint,0);
        if(fd>=0){
            ssize_t size=read(fd,buf,sizeof buf);
            close(fd);
            if(size>0)return write(STDOUT_FILENO,buf,size)==size?0:1;
        }
    }
    // Host key confirmation, key passphrases, MFA and retries stay interactive.
    int flags=RPP_REQUIRE_TTY;
    if(hint && !strcmp(hint,"none"))return 0;
    if(hint && !strcmp(hint,"confirm"))flags|=RPP_ECHO_ON;
    if(!readpassphrase(prompt,buf,sizeof buf,flags))return 1;
    puts(buf);
    return 0;
}
int launch(int *master,const char *host,const char *user,const char *port,const char *home,const char *helper,const char *endpoint){
    struct winsize size={24,80,0,0};
    int pid=forkpty(master,NULL,NULL,&size);
    if(pid==0){
        signal(SIGPIPE,SIG_DFL);
        chdir(home);
        if(*endpoint){
            char target[512];
            snprintf(target,sizeof target,"%s@%s",user,host);
            setenv("PULSE_TARGET",target,1);
            setenv("PULSE_ENDPOINT",endpoint,1);
            setenv("SSH_ASKPASS",helper,1);
            setenv("SSH_ASKPASS_REQUIRE","force",1);
        }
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
    // An interactive SSH connection uses raw mode even when remote sudo reads a line.
    return tcgetattr(fd,&t)==0 && !(t.c_lflag&ECHO);
}
