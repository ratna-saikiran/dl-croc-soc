// vcdpick <in.vcd> <scope>: keep only one scope of a VCD
#include <cstdio>
#include <cstring>
#include <string>
#include <unordered_set>
#include <vector>
int main(int c,char**v){ FILE*f=fopen(v[1],"r"); static char l[1<<16]; std::unordered_set<std::string> ids; int depth=0,in=-1; bool body=false; std::string ts; bool pend=false;
 while(fgets(l,sizeof l,f)){
  if(!body){ char*p=l; while(*p==' ')p++;
   if(!strncmp(p,"$timescale",10)) fputs(p,stdout);
   else if(!strncmp(p,"$scope",6)){ char n[4096]; sscanf(p,"$scope %*s %4095s",n); depth++; if(in<0&&!strcmp(n,v[2])) in=depth; if(in>=0) fputs(p,stdout);}
   else if(!strncmp(p,"$upscope",8)){ if(in>=0) fputs(p,stdout); if(depth==in) in=-1; depth--; }
   else if(!strncmp(p,"$var",4)&&in>=0){ char id[64]; sscanf(p,"$var %*s %*s %63s",id); ids.insert(id); fputs(p,stdout);}
   else if(!strncmp(p,"$enddef",7)){ fputs(p,stdout); body=true; }
   continue; }
  if(l[0]=='#'){ ts=l; pend=true; continue; }
  char*i; if(l[0]=='b'){ i=strchr(l,' '); if(!i) continue; i++; } else if(strchr("01xz",l[0])) i=l+1; else continue;
  std::string s(i,strcspn(i,"\r\n")); if(!ids.count(s)) continue;
  if(pend){ fputs(ts.c_str(),stdout); pend=false; } fputs(l,stdout);
 } fputs(ts.c_str(),stdout); }
