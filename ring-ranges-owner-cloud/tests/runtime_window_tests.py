#!/usr/bin/env python3
"""Build and run brace-extracted production lifecycle code with UIKit substitutes."""
import pathlib, re, subprocess, sys
import window_lifecycle_checks as extract

ROOT=pathlib.Path(__file__).resolve().parent

def block_to_queued_lambda(fn):
    pat=r"dispatch_async\s*\(\s*dispatch_get_main_queue\(\)\s*,\s*\^\{(.*?)\}\s*\);"
    out,n=re.subn(pat,lambda m:"enqueue([=]() {"+m.group(1)+"});",fn,flags=re.S)
    if n!=1: raise ValueError(f"expected one main-queue block in extracted callback, found {n}")
    return out

def translate_callback(fn):
    x=block_to_queued_lambda(fn)
    reps=[
      ("NSNotification *notification","Notification *notification"),
      ("Class<TPRuntimeWindowBinding> binding","Binding *binding"),
      ("id candidate = notification.object","Window *candidate = notification->object"),
      ("![candidate isKindOfClass:target]","!candidate->targetClass"),
      ("UIWindow *source = (UIWindow *)candidate","Window *source = candidate"),
      ("source.isHidden","source->isHidden"),
      ("UIWindowScene *scene = source.windowScene","Scene *scene = source->windowScene"),
      ("![scene.windows containsObject:source]","!scene->contains(source)"),
      ("NSError *error = nil","Error *error = nullptr"),
      ("if (!TPBindExistingVisibleWindow(target, binding, &error))","if (!TPBindExistingVisibleWindow(target, binding, &error))"),
    ]
    for a,b in reps:
        if a not in x: raise ValueError("callback translation seam not found: "+a)
        x=x.replace(a,b)
    # Convert Objective-C string literals for C++; preserve their contents.
    x=re.sub(r'@"((?:\\.|[^"\\])*)"', r'"\1"', x)
    x=x.replace("%@", "%s").replace("error.code", "error->code").replace("error.localizedDescription", "error->message")
    if any(s in x for s in ('@"', "[candidate", "[scene.", "UIWindow", "NSError", "NSNotification", "Class<")):
        raise ValueError("untranslated Objective-C syntax in observer callback")
    return x

def translate_setter(fn):
    x=block_to_queued_lambda(fn)
    reps=[
      ("UIWindow *window","Window *window"),
      ("UIWindowScene *scene","Scene *scene"),
      ("((void (*)(id, SEL, UIWindowScene *))gOriginalWindowSceneSetter)(window, selector, scene);","gOriginalWindowSceneSetter(window, selector, scene);"),
      ("__weak UIWindow *observedWindow","Window *observedWindow"),
      ("UIWindowScene *observedScene","Scene *observedScene"),
      ("observedWindow","observedWindow"),
      ("UIWindow *source = observedWindow","Window *source = observedWindow"),
      ("source.windowScene","source->windowScene"),
      ("source.isHidden","source->isHidden"),
      ("Class<TPRuntimeWindowBinding> binding =\n            (Class<TPRuntimeWindowBinding>)NSClassFromString(@\"TPRuntimeWindowHost\");","Binding *binding = setterBinding;"),
      ("NSError *error = nil","Error *error = nullptr"),
      ("[binding bindWindow:source scene:observedScene error:&error]","binding->bindWindow(source, observedScene, &error)"),
    ]
    for a,b in reps:
        if a not in x: raise ValueError("setter translation seam not found: "+a)
        x=x.replace(a,b)
    x=x.replace("id, SEL, UIWindowScene *","Window *, SEL, Scene *")
    # Convert Objective-C string literals and NSError properties for C++ shim.
    x=re.sub(r'@"((?:\\.|[^"\\])*)"', r'"\1"', x)
    x=x.replace("%@", "%s").replace("error.code", "error->code").replace("error.localizedDescription", "error->message")
    if any(s in x for s in ("@", "[binding", "UIWindow", "NSError", "Class<", "NSClassFromString", "__weak")):
        raise ValueError("untranslated Objective-C syntax in scene setter")
    return x

PRELUDE=r'''#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <functional>
#include <set>
#include <string>
#include <utility>
#include <vector>
#include <atomic>
using BOOL=bool; using NSUInteger=unsigned long; using NSInteger=long; using SEL=int; using Class=bool;
#define YES true
#define NO false
#define nil nullptr
#define OS_LOG_DEFAULT 0
#define os_log_error(...) ((void)0)
struct Scene; struct Window;
struct Error { int code=0; std::string message; };
using NSError=Error;
struct Window { bool targetClass=true; bool isHidden=false; Scene *windowScene=nullptr; };
struct Scene { bool isWindowScene=true; std::vector<Window*> windows; bool contains(Window*w)const{return std::find(windows.begin(),windows.end(),w)!=windows.end();} };
using UIWindow=Window; using UIWindowScene=Scene; using UIScene=Scene;
struct Application { std::vector<Scene*> connectedScenes; static Application *current; static Application *sharedApplication(){return current;} };
Application *Application::current=nullptr;
struct Notification { Window *object=nullptr; };
using NSNotification=Notification;
struct Binding {
 bool reject=false; int calls=0; int creates=0; Window *lastWindow=nullptr; Scene *lastScene=nullptr;
 std::set<std::pair<Window*,Scene*>> owners;
 bool bindWindow(Window*w,Scene*s,Error**e){++calls;lastWindow=w;lastScene=s;if(reject){static Error denied{77,"binding denied"};if(e)*e=&denied;return false;}if(!w||!s||w->windowScene!=s){static Error mismatch{78,"scene mismatch"};if(e)*e=&mismatch;return false;}if(owners.insert({w,s}).second)++creates;if(e)*e=nullptr;return true;}
};
static std::atomic<bool> gWindowBindingEnabled{true};
static int lastStatus=-1;
static void TPRuntimeRecordWindowBootstrapStatus(NSInteger n){lastStatus=(int)n;}
static Error *TPWindowAdmissionError(NSInteger c,const char*d){static Error e;e.code=(int)c;e.message=d;return &e;}
using IMP=void(*)(Window*,SEL,Scene*);
static IMP gOriginalWindowSceneSetter=nullptr;
static Binding *setterBinding=nullptr;
static std::vector<std::function<void()>> pending;
static void enqueue(std::function<void()> f){pending.push_back(std::move(f));}
static void drain(){auto q=std::move(pending);pending.clear();for(auto &f:q)f();}
static void setScene(Window*w,SEL,Scene*s){w->windowScene=s;}
static int checks=0;
static void check(bool ok,const char*name){++checks;if(!ok){std::fprintf(stderr,"FAIL %s\\n",name);std::exit(1);}std::printf("PASS %s\\n",name);}
'''

def main():
    if len(sys.argv)!=2: raise SystemExit("usage: runtime_window_tests.py CANDIDATE.mm")
    source=pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
    ok,why=extract.validate(source)
    if not ok: raise SystemExit("production source contracts failed: "+why)
    parts={n:extract.extract_function(source,n) for n in extract.NAMES[:3]}
    snap=extract.transpile_snapshot(parts["TPBindExistingVisibleWindow"])
    cb=translate_callback(parts["TPObservedWindowDidBecomeVisible"])
    setter=translate_setter(parts["TPObservedWindowSceneSetter"])
    test=r'''int main(){
 Application app; Application::current=&app; bool target=true; Error *err=nullptr;
 // Startup snapshot: existing visible exact-target window binds once.
 {Binding b;Scene s;Window w;w.windowScene=&s;s.windows={&w};app.connectedScenes={&s};
  check(TPBindExistingVisibleWindow(target,&b,&err)&&b.calls==1&&b.lastWindow==&w&&b.lastScene==&s,"startup already-visible snapshot");}
 // Scene first, then notification: extracted observer calls the extracted unique snapshot.
 {Binding b;Scene s;Window w;w.windowScene=&s;s.windows={&w};app.connectedScenes={&s};Notification n{&w};
  TPObservedWindowDidBecomeVisible(&n,target,&b);drain();check(b.calls==1&&b.lastWindow==&w&&b.lastScene==&s,"scene-before-visible observer");}
 // Visible first without scene is rejected; the actual setter observer later binds.
 {Binding b;Scene s;Window w;app.connectedScenes={&s};Notification n{&w};setterBinding=&b;gOriginalWindowSceneSetter=setScene;
  TPObservedWindowDidBecomeVisible(&n,target,&b);drain();check(b.calls==0&&lastStatus==9,"visible-before-scene fails closed");
  TPObservedWindowSceneSetter(&w,0,&s);drain();check(b.calls==1&&b.lastScene==&s,"scene setter after visible binds");}
 // Non-target object, hidden sender, missing Scene, and sender not in its Scene reject.
 {Binding b;Scene s;Window w;w.targetClass=false;w.windowScene=&s;s.windows={&w};Notification n{&w};int before=b.calls;
  TPObservedWindowDidBecomeVisible(&n,target,&b);drain();check(b.calls==before,"non-target notification rejected");}
 {Binding b;Scene s;Window w;w.isHidden=true;w.windowScene=&s;s.windows={&w};Notification n{&w};
  TPObservedWindowDidBecomeVisible(&n,target,&b);drain();check(b.calls==0,"hidden notification rejected");}
 {Binding b;Window w;Notification n{&w};lastStatus=-1;TPObservedWindowDidBecomeVisible(&n,target,&b);drain();check(b.calls==0&&lastStatus==9,"missing Scene notification rejected");}
 {Binding b;Scene s;Window w;w.windowScene=&s;Notification n{&w};
  TPObservedWindowDidBecomeVisible(&n,target,&b);drain();check(b.calls==0,"scene membership mismatch rejected");}
 // More than one visible target is ambiguous; no host call is made.
 {Binding b;Scene s;Window a,bw;a.windowScene=bw.windowScene=&s;s.windows={&a,&bw};app.connectedScenes={&s};Notification n{&a};
  TPObservedWindowDidBecomeVisible(&n,target,&b);drain();check(b.calls==0&&lastStatus==8,"multiple visible targets rejected");}
 // Duplicate events reuse the same exact source/Scene pair (host is idempotent shim).
 {Binding b;Scene s;Window w;w.windowScene=&s;s.windows={&w};app.connectedScenes={&s};Notification n{&w};
  TPObservedWindowDidBecomeVisible(&n,target,&b);drain();TPObservedWindowDidBecomeVisible(&n,target,&b);drain();
  check(b.calls==2&&b.creates==1&&b.lastWindow==&w&&b.lastScene==&s,"duplicate visible reuses same binding pair");}
 // A stale old-window notification may trigger a fresh snapshot, but cannot select that old window.
 {Binding b;Scene oldS,newS;Window oldW,newW;oldW.windowScene=&oldS;oldS.windows={&oldW};newW.windowScene=&newS;newS.windows={&newW};app.connectedScenes={&newS};Notification n{&oldW};
  TPObservedWindowDidBecomeVisible(&n,target,&b);drain();check(b.calls==1&&b.lastWindow==&newW&&b.lastWindow!=&oldW,"stale old window cannot hijack snapshot");}
 // Queued old-scene setter callback is discarded after a newer Scene assignment.
 {Binding b;Scene oldS,newS;Window w;app.connectedScenes={&newS};setterBinding=&b;gOriginalWindowSceneSetter=setScene;
  TPObservedWindowSceneSetter(&w,0,&oldS);TPObservedWindowSceneSetter(&w,0,&newS);drain();
  check(b.calls==1&&b.lastWindow==&w&&b.lastScene==&newS,"stale old Scene setter cannot hijack");}
 // Hidden snapshot rejects; and binding rejection preserves supplied error/status.
 {Binding b;Scene s;Window w;w.isHidden=true;w.windowScene=&s;s.windows={&w};app.connectedScenes={&s};lastStatus=-1;
  check(!TPBindExistingVisibleWindow(target,&b,&err)&&b.calls==0&&lastStatus==6,"hidden snapshot rejected");}
 {Binding b;Scene s;Window w;w.windowScene=&s;s.windows={&w};app.connectedScenes={&s};b.reject=true;err=nullptr;
  check(!TPBindExistingVisibleWindow(target,&b,&err)&&err&&err->code==77&&lastStatus==1077,"bind rejection preserves error and status");}
 std::printf("TOTAL %d runtime assertions passed\\n",checks);return 0;
}'''
    generated="\n".join((PRELUDE,snap,cb,setter,test))
    out=ROOT/"window_lifecycle_extracted.cpp"; out.write_text(generated,encoding="utf-8")
    exe=ROOT/"window_lifecycle_extracted"
    cc=subprocess.run(["clang++","-std=c++17","-Wall","-Wextra","-Werror","-O0",str(out),"-o",str(exe)],capture_output=True,text=True)
    if cc.returncode: print(cc.stdout+cc.stderr);raise SystemExit(cc.returncode)
    print("clang++: extracted production control-flow harness compiled")
    run=subprocess.run([str(exe)],capture_output=True,text=True)
    print(run.stdout,end="");print(run.stderr,end="",file=sys.stderr)
    if run.returncode: raise SystemExit(run.returncode)
    # Missing-declaration negative controls must fail the same source contract.
    for needle in ("static id gWindowVisibleObserver = nil;", "Method method = target ? class_getInstanceMethod(target, setter) : nullptr;"):
        mutated=source.replace(needle,"",1)
        accepted,_=extract.validate(mutated)
        if accepted: raise SystemExit("negative declaration test was accepted: "+needle)
    print("PASS missing observer_decl/method_decl negative controls rejected")
    return 0
if __name__=="__main__": raise SystemExit(main())
