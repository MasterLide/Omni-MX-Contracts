import assert from "node:assert/strict";
import { describe, it } from "node:test";

import { network } from "hardhat";
import { keccak256, encodeFunctionData, stringToBytes, Address } from "viem";

describe("PancakeSwap", async function () {
  const { viem } = await network.connect();
  const publicClient = await viem.getPublicClient();
  const [senderClient, test] = await viem.getWalletClients();

  const pancakeFactory = await viem.deployContract("PancakeFactory",[senderClient.account.address]);
  const wbnb = await viem.deployContract("WBNB");
  const pancakeRouter = await viem.deployContract("PancakeRouter",[pancakeFactory.address,wbnb.address]);
  const mainToken = await viem.deployContract("MainToken",[1000000000000000000n,senderClient.account.address]);
  const subToken = await viem.deployContract("SubToken");
  await subToken.write.initialize(["SubToken","SBT",18,2000000000000000000n,senderClient.account.address]);

  it("Should able to create PancakePair and addLiquidity", async function () {
    const init_code_hash = await pancakeFactory.read.INIT_CODE_PAIR_HASH();
    console.log(init_code_hash);
    await mainToken.write.approve([pancakeRouter.address,1000000000000000000n]);
    await subToken.write.approve([pancakeRouter.address,1000000000000000000n]);
    await pancakeRouter.write.addLiquidity([
      mainToken.address,
      subToken.address,
      1000000000000000000n,
      1000000000000000000n,
      0n,
      0n,
      senderClient.account.address,
      (await publicClient.getBlock()).timestamp + 100n
    ]);
    const f1 = await pancakeFactory.read.getPair([mainToken.address,subToken.address]);
    const lp = await viem.getContractAt("PancakePair",f1 as Address);
    assert(await lp.read.balanceOf([senderClient.account.address]) > 0);
  });

  it("Should able to swap", async function () {
    const f1 = await pancakeRouter.read.getAmountsOut([100000000000000000n,[subToken.address,mainToken.address]]);  
    await subToken.write.approve([pancakeRouter.address,100000000000000000n]);
    await pancakeRouter.write.swapExactTokensForTokens([
      100000000000000000n,
      0n,
      [subToken.address,mainToken.address],
      senderClient.account.address,
      (await publicClient.getBlock()).timestamp + 100n
    ])
    assert.equal((f1 as bigint[])[1], await mainToken.read.balanceOf([senderClient.account.address]));
    assert.equal(900000000000000000n, await subToken.read.balanceOf([senderClient.account.address]));

    const f2 = await pancakeRouter.read.getAmountsOut([100000000000000000n,[subToken.address,mainToken.address]]);    
    assert((f2 as bigint[])[1] < (f1 as bigint[])[1]);
  });

});
