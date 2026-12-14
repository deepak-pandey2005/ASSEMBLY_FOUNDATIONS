# Project 25: 4 KB-Page B-Tree Disk Database Engine

Stores sorted 32-byte key-value records inside a 4 KB `mmap` (`MAP_SHARED` + `msync`) page using AVX2 entry shifts and $O(\log N)$ binary search.
