// Read-only subset of Bambu Studio 2.9's NetworkAgent interface. The vendor's
// signed networking module owns login, transport and printer authentication.
#import <Foundation/Foundation.h>
#import <Security/Security.h>
#include <dlfcn.h>
#include <chrono>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>
#include <unistd.h>

using std::string;
using namespace std::chrono_literals;
static NSDictionary *object(NSData *data) {
    id value = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [value isKindOfClass:NSDictionary.class] ? value : @{};
}
static NSDictionary *decode(const string &s) {
    return object([NSData dataWithBytes:s.data() length:s.size()]);
}
static NSString *str(id s) { return [s isKindOfClass:NSString.class] ? s : @""; }
static NSString *pairedCode(NSDictionary *cfg, NSString *key) {
    NSString *code = str(cfg[@"user_access_code"][key]);
    return code.length ? code : str(cfg[@"access_code"][key]);
}
static bool verified(NSURL *library) {
    SecStaticCodeRef code = nullptr;
    SecRequirementRef requirement = nullptr;
    OSStatus status = SecStaticCodeCreateWithPath((__bridge CFURLRef)library, kSecCSDefaultFlags, &code);
    if (!status) status = SecRequirementCreateWithString(
        CFSTR("anchor apple generic and certificate leaf[subject.OU] = T3UBR9Y3B2 and identifier \"libbambu_networking\""),
        kSecCSDefaultFlags, &requirement);
    if (!status) status = SecStaticCodeCheckValidity(code, kSecCSDefaultFlags, requirement);
    if (code) CFRelease(code);
    if (requirement) CFRelease(requirement);
    return !status;
}
class Network {
    void *library;
public:
    void *agent;
    Network(NSString *dir, NSString *resources, NSString *region) {
        auto url = [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"plugins/libbambu_networking.dylib"]];
        if (!verified(url) || !(library = dlopen(url.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL)))
            throw "plugin";
        string support = dir.fileSystemRepresentation;
        agent = api<void*(*)(string)>("create_agent")(support);
        if (!agent) throw "plugin";
        api<int(*)(void*,string)>("set_config_dir")(agent,support);
        api<int(*)(void*,string,string)>("set_cert_file")(agent,
            [resources stringByAppendingPathComponent:@"cert"].fileSystemRepresentation,"slicer_base64.cer");
        string country = [@[@"China",@"CHN"] containsObject:region] ? "CN" :
                         [@[@"USA",@"Europe",@"North America"] containsObject:region] ? "US" : "Others";
        api<int(*)(void*,string)>("set_country_code")(agent,country);
        api<int(*)(void*,std::function<string()>)>("set_get_country_code_fn")(agent,[country]{return country;});
    }
    template<class F> F api(const char *name) {
        void *p = dlsym(library,(string("bambu_network_")+name).c_str());
        if (!p) throw "plugin";
        return reinterpret_cast<F>(p);
    }
    void start() { api<int(*)(void*)>("start")(agent); }
};

static NSString *printerModel(NSString *resources, NSString *serial) {
    NSString *profiles = [resources stringByAppendingPathComponent:@"printers"];
    NSMutableSet<NSString *> *names = [NSMutableSet set];
    for (NSString *file in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:profiles error:nil]) {
        if (![file.pathExtension isEqualToString:@"json"]) continue;
        NSDictionary *profile = object([NSData dataWithContentsOfFile:[profiles stringByAppendingPathComponent:file]])[@"00.00.00.00"];
        if (![profile isKindOfClass:NSDictionary.class]) continue;
        NSString *prefix = str(profile[@"sn_prefix"]), *name = str(profile[@"display_name"]);
        if (prefix.length && name.length && [serial hasPrefix:prefix]) [names addObject:name];
    }
    return names.count == 1 ? names.anyObject : @"";
}

static NSDictionary *printers(Network &net, NSDictionary *cfg, NSString *resources) {
    auto found = [NSMutableDictionary dictionary];
    auto lock = std::make_shared<std::mutex>();
    using Discovery = std::function<void(string)>;
    net.api<int(*)(void*,Discovery)>("set_on_ssdp_msg_fn")(net.agent,[lock,found,cfg](string payload){
        @autoreleasepool {
            NSDictionary *d = decode(payload);
            NSString *key = str(d[@"dev_id"]), *ip = str(d[@"dev_ip"]);
            if (!key.length || !ip.length ||
                !pairedCode(cfg,key).length || ![str(d[@"connect_type"]) isEqual:@"lan"]) return;
            std::lock_guard<std::mutex> guard(*lock);
            found[key] = @{@"key":key, @"name":str(d[@"dev_name"]), @"model":str(d[@"dev_type"]), @"ip":ip};
        }
    });
    net.start();
    net.api<bool(*)(void*,bool,bool)>("start_discovery")(net.agent,true,true);
    unsigned status = 0;
    string body;
    bool login = net.api<bool(*)(void*)>("is_user_login")(net.agent);
    if (login) net.api<int(*)(void*,unsigned*,string*)>("get_user_print_info")(net.agent,&status,&body);
    // Allow a discovery cycle even if the cloud directory answers immediately.
    std::this_thread::sleep_for(3500ms);
    std::lock_guard<std::mutex> guard(*lock);
    for (NSDictionary *d in decode(body)[@"devices"]) {
        if (status != 200 || ![d isKindOfClass:NSDictionary.class] || ![d[@"dev_online"] boolValue]) continue;
        NSString *key = str(d[@"dev_id"]);
        if (key.length && !found[key]) found[key] = @{@"key":key, @"name":str(d[@"dev_name"]),
                                                     @"model":str(d[@"dev_model_name"])};
    }
    // The account directory and the current printer's authenticated status channel are independent.
    if (login && status != 200) {
        string selected = net.api<string(*)(void*)>("get_user_selected_machine")(net.agent);
        NSString *key = [NSString stringWithUTF8String:selected.c_str()];
        if (key.length && !found[key]) {
            NSString *model = printerModel(resources,key);
            found[key] = @{@"key":key, @"name":model.length ? model : @"AMS", @"model":model, @"current":@YES};
        }
    }
    NSString *statusText = !login ? @"login" : status == 200 ? @"ok" :
                           status == 401 || status == 403 ? @"directoryDenied" : @"network";
    return @{@"devices":found.allValues, @"status":statusText};
}

static NSDictionary *readPrinter(Network &net, NSDictionary *cfg, NSDictionary *device) {
    NSString *key = str(device[@"key"]);
    if (!key.length) throw "device";
    string serial = key.UTF8String;
    bool local = [str(device[@"ip"]) length] > 0;
    auto lock = std::make_shared<std::mutex>();
    struct Report { NSDictionary *value = nil; };
    auto report = std::make_shared<Report>();
    using Message = std::function<void(string,string)>;
    net.api<int(*)(void*,Message)>(local ? "set_on_local_message_fn" : "set_on_message_fn")(
        net.agent,[lock,report,serial](string id,string body){
            if (id != serial) return;
            @autoreleasepool {
                NSDictionary *p = decode(body)[@"print"];
                if (![p isKindOfClass:NSDictionary.class] || [p[@"msg"] integerValue] != 0) return;
                NSDictionary *ams = p[@"ams"];
                if (![ams isKindOfClass:NSDictionary.class] || ![ams[@"ams"] isKindOfClass:NSArray.class]) return;
                std::lock_guard<std::mutex> guard(*lock);
                report->value = @{@"ams":ams, @"nozzle":p[@"nozzle_diameter"] ?: @"0.4", @"virtual":p[@"vir_slot"] ?: p[@"vt_tray"] ?: @[]};
            }
        });
    net.start();
    if (local) {
        NSString *code = pairedCode(cfg,key);
        if (!code.length) throw "login";
        if (net.api<int(*)(void*,string,string,string,string,bool)>("connect_printer")(
            net.agent,serial,str(device[@"ip"]).UTF8String,"bblp",code.UTF8String,true) != 0) throw "offline";
    } else {
        if (!net.api<bool(*)(void*)>("is_user_login")(net.agent)) throw "login";
        net.api<int(*)(void*)>("connect_server")(net.agent);
        auto connected = net.api<bool(*)(void*)>("is_server_connected");
        for (int i=0; i<40 && !connected(net.agent); ++i) std::this_thread::sleep_for(150ms);
        if (!connected(net.agent)) throw "network";
        net.api<void(*)(void*,bool)>("enable_multi_machine")(net.agent,true);
        net.api<int(*)(void*,string)>("start_subscribe")(net.agent,"app");
        net.api<int(*)(void*,std::vector<string>)>("add_subscribe")(net.agent,{serial});
    }
    auto request = net.api<int(*)(void*,string,string,int,int)>(local ? "send_message_to_printer" : "send_message");
    for (int i=0; i<64; ++i) {
        if (i==5 || i==32) request(net.agent,serial,R"({"pushing":{"sequence_id":"1","command":"pushall","version":1,"push_target":1}})",0,0);
        std::this_thread::sleep_for(150ms);
        std::lock_guard<std::mutex> guard(*lock);
        if (report->value) return report->value;
    }
    throw "offline";
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 4) return 1;
        alarm(27);
        // Network module diagnostics may contain private session information.
        freopen("/dev/null","w",stdout);
        freopen("/dev/null","w",stderr);
        NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/BambuStudio"];
        NSDictionary *cfg = object([NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"BambuStudio.conf"]]);
        NSDictionary *result;
        try {
            Network net(dir,@(argv[1]),str(cfg[@"app"][@"region"]));
            NSDictionary *selection = object([NSData dataWithContentsOfFile:@(argv[2])]);
            result = selection.count ? readPrinter(net,cfg,selection) : printers(net,cfg,@(argv[1]));
        } catch (const char *reason) { result = @{@"error":@(reason)}; }
        NSData *data = [NSJSONSerialization dataWithJSONObject:result options:0 error:nil];
        _exit([data writeToFile:@(argv[3]) atomically:YES] ? 0 : 1);
    }
}
