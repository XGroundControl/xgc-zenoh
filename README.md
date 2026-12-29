# Zenoh SDK

The xgc-zenoh package supplies Zenoh 1.10.2 C and C++ interfaces and
the zenohd router. Both amd64 and arm64 use native builds.

| Ubuntu | Python binding |
| --- | --- |
| 18.04 | Isolated Python 3.12 at /opt/xgc2/zenoh/bin/python |
| 20.04 | System Python 3.8 |
| 22.04 | Native SDK and router only |
| 24.04 | System Python 3.12 |

## Install and check

Configure the signed package source for your Ubuntu release first.

```sh
sudo apt update
sudo apt install xgc-zenoh
/opt/xgc2/zenoh/bin/zenohd --version
```

## Link a C++ program

In a CMake project with an existing C++17 executable named example.

```cmake
find_package(zenohc 1.10.2 EXACT CONFIG REQUIRED)
find_package(zenohcxx 1.10.2 EXACT CONFIG REQUIRED)
target_link_libraries(example PRIVATE zenohcxx::zenohc)
```

## Build inputs and licenses

Run .xgc2/scripts/check_source_pins.sh to verify the inputs. The source
archives are pinned in [zenoh.lock](zenoh.lock). The SDK uses no Git
submodules. The native build checks the original hashes, generated
locks, Python ABI, CMake exports and installed UDP communication.

See [NOTICE](NOTICE) for the license boundaries, component notices and
links to corresponding sources. The XGC packaging license applies only
to the identified packaging materials.
